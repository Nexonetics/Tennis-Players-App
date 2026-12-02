/// ViewModel / state manager for the College Basketball Odds screen.
///
/// Mirrors the data loading, filtering, sorting, live score polling,
/// standings filtering, and admin refresh behavior of
/// `web/src/app/college-basketball/page.tsx` and `web/src/hooks/useCbbLiveScores.ts`.
library;

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import '../domain/cbb_model.dart';
import '../models/college_basketball.dart';
import '../repositories/college_basketball_repository.dart';
import '../services/cbb_live_scores_service.dart';
import '../services/college_basketball_service.dart';

const int kHideGamesStartedHoursAgo = 4;
const int kOddsStaleHours = 20;
const int kStandingsPageSize = 50;
const Duration kLiveRefreshInterval = Duration(seconds: 30);
const Duration kLiveLookahead = Duration(minutes: 10);
const Duration kLiveLookback = Duration(hours: 6);

enum CbbTab { games, teams }

enum CbbGameFilter {
  all('All games'),
  leans('With a lean'),
  upsets('Upset watch');

  final String label;
  const CbbGameFilter(this.label);
}

enum CbbGameSort {
  time('Tip-off time'),
  confidence('Most confident pick'),
  edge('Biggest edge');

  final String label;
  const CbbGameSort(this.label);
}

class AnalysedCbbGame {
  final CbbGame game;
  final CbbGamePrediction? prediction;
  final bool started;
  final List<CbbLeanItem> leans;

  const AnalysedCbbGame({
    required this.game,
    required this.prediction,
    required this.started,
    required this.leans,
  });

  double get strongestLean => leans.isEmpty
      ? -1.0
      : leans.map((l) => l.strength).reduce(math.max);
}

class CbbLeanEntry {
  final CbbGame game;
  final CbbLeanItem lean;

  const CbbLeanEntry({required this.game, required this.lean});
}

class CbbRefreshNotice {
  final bool ok;
  final String text;

  const CbbRefreshNotice({required this.ok, required this.text});
}

class _DayScoreEntry {
  final List<EspnCbbGame> games;
  final DateTime fetchedAt;

  const _DayScoreEntry({required this.games, required this.fetchedAt});
}

class CollegeBasketballProvider with ChangeNotifier {
  final CollegeBasketballRepository _repository;
  final bool _ownsRepository;
  final DateTime Function() _nowProvider;

  CollegeBasketballProvider({
    CollegeBasketballRepository? repository,
    DateTime Function()? nowProvider,
  })  : _repository = repository ?? CollegeBasketballRepository(),
        _ownsRepository = repository == null,
        _nowProvider = nowProvider ?? DateTime.now;

  CollegeBasketballData? _data;
  CollegeBasketballData? get data => _data;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool _hasAttemptedLoad = false;
  bool get hasAttemptedLoad => _hasAttemptedLoad;

  bool _isRefreshing = false;
  bool get isRefreshing => _isRefreshing;

  String? _loadError;
  String? get loadError => _loadError;

  CbbRefreshNotice? _refreshNotice;
  CbbRefreshNotice? get refreshNotice => _refreshNotice;

  String? _sessionAdminKey;
  String? get sessionAdminKey => _sessionAdminKey;

  DateTime _now = DateTime.now().toUtc();
  DateTime get now => _now;

  CbbTab _tab = CbbTab.games;
  CbbTab get tab => _tab;

  CbbGender _gender = CbbGender.men;
  CbbGender get gender => _gender;

  CbbGameFilter _filter = CbbGameFilter.all;
  CbbGameFilter get filter => _filter;

  CbbGameSort _sort = CbbGameSort.time;
  CbbGameSort get sort => _sort;

  String _standingsQuery = '';
  String get standingsQuery => _standingsQuery;

  String _standingsConference = 'All';
  String get standingsConference => _standingsConference;

  int _standingsLimit = kStandingsPageSize;
  int get standingsLimit => _standingsLimit;

  Map<String, CbbLiveScore> _liveScores = const {};
  Map<String, CbbLiveScore> get liveScores => _liveScores;

  final Map<String, _DayScoreEntry> _dayCache = {};
  final Map<String, String> _lastScoreSignature = {};

  bool _isScreenActive = false;
  bool _livePollInFlight = false;
  Timer? _liveTimer;
  bool _isDisposed = false;

  // Cached derived views for active league/now
  CbbLeague? _cachedAnalysedLeague;
  DateTime? _cachedAnalysedNow;
  List<AnalysedCbbGame> _cachedAnalysed = const [];

  CbbLeague? get activeLeague => _data?.leagueFor(_gender);

  List<AnalysedCbbGame> get analysedGames {
    final league = activeLeague;
    if (league == null) return const [];
    if (identical(_cachedAnalysedLeague, league) && _cachedAnalysedNow == _now) {
      return _cachedAnalysed;
    }

    final teamsById = <String, CbbTeam>{
      for (final t in league.teams) t.id: t,
    };
    final cutoff =
        _now.subtract(const Duration(hours: kHideGamesStartedHoursAgo));

    final result = <AnalysedCbbGame>[];
    for (final game in league.games) {
      final tipoff = game.commenceDateTime;
      if (tipoff == null || !tipoff.isAfter(cutoff)) continue;
      final prediction = predictGame(game, teamsById: teamsById);
      final started = !tipoff.isAfter(_now);
      final leans =
          prediction != null && !started ? describeLeans(game, prediction) : const <CbbLeanItem>[];
      result.add(
        AnalysedCbbGame(
          game: game,
          prediction: prediction,
          started: started,
          leans: leans,
        ),
      );
    }

    _cachedAnalysedLeague = league;
    _cachedAnalysedNow = _now;
    _cachedAnalysed = result;
    return result;
  }

  Map<CbbGameFilter, int> get filterCounts {
    final all = analysedGames;
    return {
      CbbGameFilter.all: all.length,
      CbbGameFilter.leans: all.where((a) => a.leans.isNotEmpty).length,
      CbbGameFilter.upsets:
          all.where((a) => a.prediction?.recordsDisagree == true).length,
    };
  }

  List<AnalysedCbbGame> get visibleGames {
    final list = analysedGames.where((a) {
      switch (_filter) {
        case CbbGameFilter.all:
          return true;
        case CbbGameFilter.leans:
          return a.leans.isNotEmpty;
        case CbbGameFilter.upsets:
          return a.prediction?.recordsDisagree == true;
      }
    }).toList();

    int isLiveScore(AnalysedCbbGame a) =>
        _liveScores[a.game.id]?.state == CbbLiveState.live ? 1 : 0;

    list.sort((a, b) {
      final liveCmp = isLiveScore(b).compareTo(isLiveScore(a));
      if (liveCmp != 0) return liveCmp;

      switch (_sort) {
        case CbbGameSort.confidence:
          return (b.prediction?.pickProb ?? 0)
              .compareTo(a.prediction?.pickProb ?? 0);
        case CbbGameSort.edge:
          return b.strongestLean.compareTo(a.strongestLean);
        case CbbGameSort.time:
          return a.game.commenceTime.compareTo(b.game.commenceTime);
      }
    });
    return list;
  }

  int get upcomingGamesCount =>
      analysedGames.where((a) => !a.started).length;

  List<CbbLeanEntry> get topLeans {
    const kindOrder = {
      CbbLeanKind.moneyline: 0,
      CbbLeanKind.spread: 1,
      CbbLeanKind.total: 2,
    };
    final entries = <CbbLeanEntry>[
      for (final a in analysedGames)
        for (final lean in a.leans) CbbLeanEntry(game: a.game, lean: lean),
    ];
    entries.sort((a, b) {
      final kindCmp =
          kindOrder[a.lean.kind]!.compareTo(kindOrder[b.lean.kind]!);
      if (kindCmp != 0) return kindCmp;
      return b.lean.strength.compareTo(a.lean.strength);
    });
    return entries;
  }

  List<String> get conferences {
    final league = activeLeague;
    if (league == null) return const ['All'];
    final set = <String>{};
    for (final t in league.teams) {
      if (t.conference.isNotEmpty) {
        set.add(t.conference);
      }
    }
    final sorted = set.toList()..sort();
    return ['All', ...sorted];
  }

  List<CbbTeam> get filteredTeams {
    final league = activeLeague;
    if (league == null) return const [];
    final q = _standingsQuery.trim().toLowerCase();
    final conf =
        conferences.contains(_standingsConference) ? _standingsConference : 'All';

    return league.teams.where((t) {
      if (conf != 'All' && t.conference != conf) return false;
      if (q.isEmpty) return true;
      return t.name.toLowerCase().contains(q) ||
          t.abbreviation.toLowerCase() == q ||
          t.conference.toLowerCase().contains(q);
    }).toList();
  }

  double? oddsAgeHours(CbbLeague league) {
    final raw = league.oddsUpdatedAt;
    if (raw == null) return null;
    final parsed = DateTime.tryParse(raw)?.toUtc();
    if (parsed == null) return null;
    return _now.difference(parsed).inMilliseconds / 3600000.0;
  }

  bool isOddsStale(CbbLeague league) {
    final age = oddsAgeHours(league);
    return age != null && age > kOddsStaleHours;
  }

  String timeAgo(String? iso) {
    if (iso == null || iso.isEmpty) return 'never';
    final parsed = DateTime.tryParse(iso)?.toUtc();
    if (parsed == null) return 'never';
    final mins = (_now.difference(parsed).inMilliseconds / 60000.0).round();
    if (mins < 1) return 'just now';
    if (mins < 60) return '$mins min ago';
    final hours = (mins / 60.0).round();
    if (hours < 48) return '$hours hr ago';
    return '${(hours / 24.0).round()} days ago';
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> loadInitialData() async {
    if (_isLoading || _hasAttemptedLoad) return;
    _isLoading = true;
    _loadError = null;
    _safeNotify();

    try {
      final loaded = await _repository.getLatestData();
      _data = loaded;
      _now = _nowProvider().toUtc();
      _invalidateAnalysedCache();
    } catch (e) {
      _loadError = e.toString();
    } finally {
      _hasAttemptedLoad = true;
      _isLoading = false;
      _safeNotify();
    }

    if (_isScreenActive) {
      await pollLiveScores(forceBuildMap: true);
    }
  }

  Future<void> refreshFromBackend() async {
    if (_isLoading) return;
    _loadError = null;
    try {
      final loaded = await _repository.getLatestData(forceRefresh: true);
      if (loaded != null) {
        _data = loaded;
      }
      _now = _nowProvider().toUtc();
      _invalidateAnalysedCache();
    } catch (e) {
      _loadError = e.toString();
    }
    _safeNotify();
    await pollLiveScores(forceDue: true, forceBuildMap: true);
  }

  Future<bool> fetchLatestOdds(String adminKey) async {
    final trimmed = adminKey.trim();
    if (trimmed.isEmpty || _isRefreshing) return false;

    _isRefreshing = true;
    _refreshNotice = null;
    _safeNotify();

    try {
      final fresh = await _repository.refreshOdds(trimmed);
      _sessionAdminKey = trimmed;
      _data = fresh;
      _now = _nowProvider().toUtc();
      _invalidateAnalysedCache();
      final remaining = fresh.oddsApiCredits?.remaining;
      _refreshNotice = CbbRefreshNotice(
        ok: true,
        text: remaining != null
            ? 'Odds updated · $remaining credits left this month'
            : 'Odds updated',
      );
      _safeNotify();
      await pollLiveScores(forceDue: true, forceBuildMap: true);
      return true;
    } on AdminAuthException catch (e) {
      _sessionAdminKey = null;
      _refreshNotice = CbbRefreshNotice(ok: false, text: e.message);
      return false;
    } catch (e) {
      final msg = e is CollegeBasketballException ? e.message : e.toString();
      _refreshNotice = CbbRefreshNotice(ok: false, text: msg);
      return false;
    } finally {
      _isRefreshing = false;
      _safeNotify();
    }
  }

  void setTab(CbbTab next) {
    if (_tab == next) return;
    _tab = next;
    _safeNotify();
  }

  void setGender(CbbGender next) {
    if (_gender == next) return;
    _gender = next;
    _standingsConference = 'All';
    _standingsLimit = kStandingsPageSize;
    _invalidateAnalysedCache();
    _safeNotify();
    if (_isScreenActive) {
      unawaited(pollLiveScores(forceBuildMap: true));
    }
  }

  void setFilter(CbbGameFilter next) {
    if (_filter == next) return;
    _filter = next;
    _safeNotify();
  }

  void setSort(CbbGameSort next) {
    if (_sort == next) return;
    _sort = next;
    _safeNotify();
  }

  void ensureGameVisibleForLean(String gameId) {
    final currentlyVisible = visibleGames.any((a) => a.game.id == gameId);
    if (!currentlyVisible && _filter != CbbGameFilter.all) {
      _filter = CbbGameFilter.all;
      _safeNotify();
    }
  }

  void setStandingsQuery(String query) {
    if (_standingsQuery == query) return;
    _standingsQuery = query;
    _standingsLimit = kStandingsPageSize;
    _safeNotify();
  }

  void setStandingsConference(String conference) {
    if (_standingsConference == conference) return;
    _standingsConference = conference;
    _standingsLimit = kStandingsPageSize;
    _safeNotify();
  }

  void loadMoreStandings() {
    _standingsLimit += kStandingsPageSize;
    _safeNotify();
  }

  void clearRefreshNotice() {
    if (_refreshNotice == null) return;
    _refreshNotice = null;
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Live score polling (mirrors `useCbbLiveScores.ts`)
  // ---------------------------------------------------------------------------

  void setScreenActive(bool active) {
    if (_isScreenActive == active) return;
    _isScreenActive = active;
    if (active) {
      _liveTimer?.cancel();
      _liveTimer = Timer.periodic(
        kLiveRefreshInterval,
        (_) => unawaited(pollLiveScores()),
      );
      unawaited(pollLiveScores(forceBuildMap: true));
    } else {
      _liveTimer?.cancel();
      _liveTimer = null;
    }
  }

  Future<void> pollLiveScores({
    bool forceDue = false,
    bool forceBuildMap = false,
  }) async {
    if (_livePollInFlight || _isDisposed) return;
    final league = activeLeague;
    if (league == null || league.games.isEmpty) {
      if (_liveScores.isNotEmpty) {
        _liveScores = const {};
        _safeNotify();
      }
      return;
    }

    final slug = scoreboardSlug(league.oddsSportKey);
    final current = _nowProvider().toUtc();

    final watchedByDay = <String, List<CbbGame>>{};
    for (final game in league.games) {
      if (game.home.teamId == null || game.away.teamId == null) continue;
      final tipoff = game.commenceDateTime;
      if (tipoff == null) continue;
      if (tipoff.isAfter(current.add(kLiveLookahead)) ||
          tipoff.isBefore(current.subtract(kLiveLookback))) {
        continue;
      }
      final day = espnDay(game.commenceTime);
      if (day.isEmpty) continue;
      watchedByDay.putIfAbsent(day, () => []).add(game);
    }

    final dueDays = <String>[];
    for (final entry in watchedByDay.entries) {
      final day = entry.key;
      final dayGames = entry.value;
      final cached = _dayCache['$slug:$day'];
      if (cached == null || forceDue) {
        dueDays.add(day);
        continue;
      }
      if (current.difference(cached.fetchedAt) <
          kLiveRefreshInterval - const Duration(seconds: 1)) {
        continue;
      }
      final needsPoll = dayGames.any((g) {
        final score = findCbbScore(g, cached.games);
        return score == null || score.state == CbbLiveState.live;
      });
      if (needsPoll) {
        dueDays.add(day);
      }
    }

    if (dueDays.isNotEmpty) {
      _livePollInFlight = true;
      try {
        final futures = dueDays.map((day) async {
          try {
            final games = await _repository.fetchScoreboard(slug, day);
            return MapEntry(day, games);
          } catch (_) {
            return MapEntry<String, List<EspnCbbGame>?>(day, null);
          }
        });
        final fetched = await Future.wait(futures);
        if (_isDisposed) return;
        final fetchedAt = _nowProvider().toUtc();
        for (final item in fetched) {
          final key = '$slug:${item.key}';
          final existing = _dayCache[key]?.games ?? const <EspnCbbGame>[];
          _dayCache[key] = _DayScoreEntry(
            games: item.value ?? existing,
            fetchedAt: fetchedAt,
          );
        }
      } finally {
        _livePollInFlight = false;
      }
    } else if (!forceBuildMap) {
      return;
    }

    if (_isDisposed) return;

    final next = <String, CbbLiveScore>{};
    for (final game in league.games) {
      final day = espnDay(game.commenceTime);
      final cached = _dayCache['$slug:$day'];
      if (cached == null) continue;
      final score = findCbbScore(game, cached.games);
      if (score == null) continue;

      final signature = '${score.away}-${score.home}';
      final before = _lastScoreSignature[game.id];
      _lastScoreSignature[game.id] = signature;
      final changed = score.state == CbbLiveState.live &&
          before != null &&
          before != signature;
      next[game.id] = score.copyWith(changed: changed);
    }

    _liveScores = next;
    _safeNotify();
  }

  void _invalidateAnalysedCache() {
    _cachedAnalysedLeague = null;
    _cachedAnalysedNow = null;
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _liveTimer?.cancel();
    if (_ownsRepository) {
      _repository.dispose();
    }
    super.dispose();
  }
}
