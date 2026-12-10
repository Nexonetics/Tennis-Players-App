/// ViewModel / state manager for the College Basketball Odds screen.
///
/// Mirrors the data loading, filtering, sorting, live score polling, finished
/// scoreboard polling, standings filtering, and admin refresh behavior of
/// `web/src/app/college-basketball/page.tsx`, `web/src/hooks/useCbbLiveScores.ts`,
/// and `web/src/hooks/useCbbFinishedGames.ts`.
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
const int kFinishedInitialDays = 2;
const int kFinishedMaxDays = 14;
const Duration kFinishedRefreshInterval = Duration(seconds: 60);
const Duration kFinishedStalePreDuration = Duration(hours: 6);

enum CbbTab { games, teams }

enum CbbGamesSubTab { upcoming, finished }

enum FinishedDayStatus { loading, ok, error }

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

class CbbScoreboardDay {
  final String day;
  final FinishedDayStatus status;
  final List<EspnCbbGame> games;
  final DateTime? fetchedAt;

  const CbbScoreboardDay({
    required this.day,
    required this.status,
    required this.games,
    this.fetchedAt,
  });
}

class FinishedBoardGame {
  final CbbGame game;
  final CbbGamePrediction? prediction;
  final CbbLiveScore live;
  final String startsAt;

  const FinishedBoardGame({
    required this.game,
    required this.prediction,
    required this.live,
    required this.startsAt,
  });
}

class FinishedDaySection {
  final String day;
  final FinishedDayStatus status;
  final List<FinishedBoardGame> boardGames;
  final List<EspnCbbGame> otherResults;
  final int totalCount;

  const FinishedDaySection({
    required this.day,
    required this.status,
    required this.boardGames,
    required this.otherResults,
    required this.totalCount,
  });

  int get shownCount => boardGames.length + otherResults.length;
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

  CbbGamesSubTab _gamesSubTab = CbbGamesSubTab.upcoming;
  CbbGamesSubTab get gamesSubTab => _gamesSubTab;

  CbbGender _gender = CbbGender.men;
  CbbGender get gender => _gender;

  CbbGameFilter _filter = CbbGameFilter.all;
  CbbGameFilter get filter => _filter;

  CbbGameSort _sort = CbbGameSort.time;
  CbbGameSort get sort => _sort;

  int _finishedDayCount = kFinishedInitialDays;
  int get finishedDayCount => _finishedDayCount;

  String _finishedQuery = '';
  String get finishedQuery => _finishedQuery;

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
  final Map<String, CbbScoreboardDay> _finishedCache = {};
  final Set<String> _finishedInFlightKeys = {};

  bool _isScreenActive = false;
  bool _livePollInFlight = false;
  Timer? _liveTimer;
  Timer? _finishedTimer;
  bool _isDisposed = false;

  // Cached derived views for active league/now
  CbbLeague? _cachedTeamsLeague;
  Map<String, CbbTeam> _cachedTeamsById = const {};
  CbbLeague? _cachedAnalysedLeague;
  DateTime? _cachedAnalysedNow;
  List<AnalysedCbbGame> _cachedAnalysed = const [];

  CbbLeague? get activeLeague => _data?.leagueFor(_gender);

  Map<String, CbbTeam> get teamsById {
    final league = activeLeague;
    if (league == null) return const {};
    if (identical(_cachedTeamsLeague, league)) {
      return _cachedTeamsById;
    }
    _cachedTeamsLeague = league;
    _cachedTeamsById = {
      for (final t in league.teams) t.id: t,
    };
    return _cachedTeamsById;
  }

  List<AnalysedCbbGame> get analysedGames {
    final league = activeLeague;
    if (league == null) return const [];
    if (identical(_cachedAnalysedLeague, league) && _cachedAnalysedNow == _now) {
      return _cachedAnalysed;
    }

    final teams = teamsById;
    final cutoff =
        _now.subtract(const Duration(hours: kHideGamesStartedHoursAgo));

    final result = <AnalysedCbbGame>[];
    for (final game in league.games) {
      final tipoff = game.commenceDateTime;
      if (tipoff == null || !tipoff.isAfter(cutoff)) continue;
      final prediction = predictGame(game, teamsById: teams);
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

  /// Active odds-board games not yet marked final by ESPN.
  List<AnalysedCbbGame> get upcomingGames => analysedGames
      .where((a) => _liveScores[a.game.id]?.state != CbbLiveState.finalState)
      .toList();

  /// Number of recent odds-board games moved to the Finished tab.
  int get finishedBoardCount => analysedGames.length - upcomingGames.length;

  Map<CbbGameFilter, int> get filterCounts {
    final upcoming = upcomingGames;
    return {
      CbbGameFilter.all: upcoming.length,
      CbbGameFilter.leans: upcoming.where((a) => a.leans.isNotEmpty).length,
      CbbGameFilter.upsets:
          upcoming.where((a) => a.prediction?.recordsDisagree == true).length,
    };
  }

  List<AnalysedCbbGame> get visibleGames {
    final list = upcomingGames.where((a) {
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
      upcomingGames.where((a) => !a.started).length;

  List<CbbLeanEntry> get topLeans {
    const kindOrder = {
      CbbLeanKind.moneyline: 0,
      CbbLeanKind.spread: 1,
      CbbLeanKind.total: 2,
    };
    final entries = <CbbLeanEntry>[
      for (final a in upcomingGames)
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

  List<String> get finishedDays =>
      recentEspnDays(_finishedDayCount, _nowProvider().toUtc());

  String? get nextFinishedDayLabel {
    if (_finishedDayCount >= kFinishedMaxDays) return null;
    final days = recentEspnDays(_finishedDayCount + 1, _nowProvider().toUtc());
    if (days.isEmpty) return null;
    return formatEspnDay(days.last);
  }

  List<FinishedDaySection> get finishedSections {
    final league = activeLeague;
    if (league == null) return const [];

    final slug = scoreboardSlug(league.oddsSportKey);
    final teams = teamsById;
    final days = finishedDays;
    final q = _finishedQuery.trim().toLowerCase();

    int compareIsoDesc(String a, String b) {
      final da = DateTime.tryParse(a)?.millisecondsSinceEpoch ?? 0;
      final db = DateTime.tryParse(b)?.millisecondsSinceEpoch ?? 0;
      return db.compareTo(da);
    }

    bool matchesText(String? value) =>
        value != null && value.toLowerCase().contains(q);

    bool sideMatches(CbbGameSide side) {
      final meta = side.teamId != null ? teams[side.teamId!] : null;
      return matchesText(side.name) ||
          matchesText(side.shortName) ||
          matchesText(meta?.name) ||
          matchesText(meta?.shortName);
    }

    bool espnTeamMatches(String id, EspnCbbTeam team) {
      final meta = teams[id];
      return matchesText(team.name) ||
          matchesText(team.shortName) ||
          matchesText(meta?.name) ||
          matchesText(meta?.shortName);
    }

    final sections = <FinishedDaySection>[];
    for (final day in days) {
      final cached = _finishedCache['$slug:$day'];
      final status = cached?.status ?? FinishedDayStatus.loading;
      final finalGames = (cached?.games ?? const <EspnCbbGame>[])
          .where((g) => g.state == CbbLiveState.finalState)
          .toList();

      final allBoardGames = <FinishedBoardGame>[];
      final matchedIds = <String>{};
      for (final game in league.games) {
        final espn = findEspnGame(game, finalGames);
        if (espn == null) continue;
        matchedIds.add(espn.id);
        final live = findCbbScore(game, [espn]);
        if (live == null) continue;
        allBoardGames.add(
          FinishedBoardGame(
            game: game,
            prediction: predictGame(game, teamsById: teams),
            live: live,
            startsAt: espn.startsAt,
          ),
        );
      }

      final allOtherResults = finalGames
          .where((e) => !matchedIds.contains(e.id))
          .toList();
      final totalCount = allBoardGames.length + allOtherResults.length;

      final filteredBoard = q.isEmpty
          ? allBoardGames
          : allBoardGames
              .where(
                (entry) =>
                    sideMatches(entry.game.away) ||
                    sideMatches(entry.game.home),
              )
              .toList();
      filteredBoard.sort((a, b) => compareIsoDesc(a.startsAt, b.startsAt));

      final filteredOther = q.isEmpty
          ? allOtherResults
          : allOtherResults
              .where(
                (e) =>
                    espnTeamMatches(e.awayId, e.awayTeam) ||
                    espnTeamMatches(e.homeId, e.homeTeam),
              )
              .toList();
      filteredOther.sort((a, b) => compareIsoDesc(a.startsAt, b.startsAt));

      sections.add(
        FinishedDaySection(
          day: day,
          status: status,
          boardGames: filteredBoard,
          otherResults: filteredOther,
          totalCount: totalCount,
        ),
      );
    }
    return sections;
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
    if (_tab == CbbTab.games && _gamesSubTab == CbbGamesSubTab.finished) {
      await pollFinishedGames(onlyDueOrMissing: true);
    }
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
      if (_tab == CbbTab.games && _gamesSubTab == CbbGamesSubTab.finished) {
        await pollFinishedGames(onlyDueOrMissing: true);
      }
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
    _syncPollingTimers();
  }

  void setGamesSubTab(CbbGamesSubTab next) {
    if (_gamesSubTab == next) return;
    _gamesSubTab = next;
    _safeNotify();
    _syncPollingTimers();
    if (next == CbbGamesSubTab.finished && !_isScreenActive) {
      unawaited(pollFinishedGames(onlyDueOrMissing: true));
    }
  }

  void showFinishedGames() {
    final changed = _tab != CbbTab.games ||
        _gamesSubTab != CbbGamesSubTab.finished;
    _tab = CbbTab.games;
    _gamesSubTab = CbbGamesSubTab.finished;
    if (changed) {
      _safeNotify();
      _syncPollingTimers();
    }
    if (!_isScreenActive) {
      unawaited(pollFinishedGames(onlyDueOrMissing: true));
    }
  }

  void setFinishedQuery(String query) {
    if (_finishedQuery == query) return;
    _finishedQuery = query;
    _safeNotify();
  }

  void loadMoreFinishedDays() {
    if (_finishedDayCount >= kFinishedMaxDays) return;
    _finishedDayCount = math.min(kFinishedMaxDays, _finishedDayCount + 1);
    _safeNotify();
    unawaited(pollFinishedGames(onlyDueOrMissing: true));
  }

  Future<void> retryFinishedGames() => pollFinishedGames(onlyDueOrMissing: true);

  void setGender(CbbGender next) {
    if (_gender == next) return;
    _gender = next;
    _standingsConference = 'All';
    _standingsLimit = kStandingsPageSize;
    _finishedDayCount = kFinishedInitialDays;
    _finishedQuery = '';
    _invalidateAnalysedCache();
    _safeNotify();
    if (_isScreenActive) {
      unawaited(pollLiveScores(forceBuildMap: true));
      if (_tab == CbbTab.games && _gamesSubTab == CbbGamesSubTab.finished) {
        unawaited(pollFinishedGames(onlyDueOrMissing: true));
      }
    } else if (_tab == CbbTab.games && _gamesSubTab == CbbGamesSubTab.finished) {
      unawaited(pollFinishedGames(onlyDueOrMissing: true));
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
  // Live & finished score polling (`useCbbLiveScores.ts`, `useCbbFinishedGames.ts`)
  // ---------------------------------------------------------------------------

  void setScreenActive(bool active) {
    if (_isScreenActive == active) return;
    _isScreenActive = active;
    _syncPollingTimers();
  }

  void _syncPollingTimers() {
    if (!_isScreenActive || _isDisposed) {
      _liveTimer?.cancel();
      _liveTimer = null;
      _finishedTimer?.cancel();
      _finishedTimer = null;
      return;
    }

    if (_liveTimer == null) {
      _liveTimer = Timer.periodic(
        kLiveRefreshInterval,
        (_) => unawaited(pollLiveScores()),
      );
      unawaited(pollLiveScores(forceBuildMap: true));
    }

    final onFinishedTab =
        _tab == CbbTab.games && _gamesSubTab == CbbGamesSubTab.finished;
    if (onFinishedTab) {
      if (_finishedTimer == null) {
        _finishedTimer = Timer.periodic(
          kFinishedRefreshInterval,
          (_) => unawaited(pollFinishedGames()),
        );
        unawaited(pollFinishedGames(onlyDueOrMissing: true));
      }
    } else {
      _finishedTimer?.cancel();
      _finishedTimer = null;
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

  bool _hasUnfinishedGames(List<EspnCbbGame> games, DateTime now) {
    final staleCutoff = now.subtract(kFinishedStalePreDuration);
    for (final g in games) {
      if (g.state == CbbLiveState.live) return true;
      if (!g.isPre) continue;
      final tip = DateTime.tryParse(g.startsAt)?.toUtc();
      if (tip != null && tip.isAfter(staleCutoff)) {
        return true;
      }
    }
    return false;
  }

  Future<void> pollFinishedGames({bool onlyDueOrMissing = false}) async {
    if (_isDisposed) return;
    final league = activeLeague;
    if (league == null) return;

    final slug = scoreboardSlug(league.oddsSportKey);
    final current = _nowProvider().toUtc();
    final days = recentEspnDays(_finishedDayCount, current);

    final toFetch = <String>[];
    var seededLoading = false;

    for (final day in days) {
      final key = '$slug:$day';
      final existing = _finishedCache[key];
      if (existing == null) {
        _finishedCache[key] = CbbScoreboardDay(
          day: day,
          status: FinishedDayStatus.loading,
          games: const [],
        );
        seededLoading = true;
        if (!_finishedInFlightKeys.contains(key)) {
          toFetch.add(day);
        }
        continue;
      }

      if (_finishedInFlightKeys.contains(key)) continue;

      if (onlyDueOrMissing) {
        final isError = existing.status == FinishedDayStatus.error;
        final stale = existing.fetchedAt == null ||
            current.difference(existing.fetchedAt!) >=
                kFinishedRefreshInterval - const Duration(seconds: 2);
        if (isError ||
            (stale && _hasUnfinishedGames(existing.games, current))) {
          toFetch.add(day);
        }
      } else {
        if (existing.status == FinishedDayStatus.error ||
            _hasUnfinishedGames(existing.games, current)) {
          toFetch.add(day);
        }
      }
    }

    if (seededLoading) {
      _safeNotify();
    }
    if (toFetch.isEmpty) return;

    for (final day in toFetch) {
      _finishedInFlightKeys.add('$slug:$day');
    }

    try {
      final results = await Future.wait(
        toFetch.map((day) async {
          try {
            final games = await _repository.fetchScoreboard(slug, day);
            return MapEntry<String, List<EspnCbbGame>?>(day, games);
          } catch (_) {
            return MapEntry<String, List<EspnCbbGame>?>(day, null);
          }
        }),
      );

      if (_isDisposed) return;
      final fetchedAt = _nowProvider().toUtc();
      for (final item in results) {
        final key = '$slug:${item.key}';
        final prev = _finishedCache[key];
        if (item.value != null) {
          _finishedCache[key] = CbbScoreboardDay(
            day: item.key,
            status: FinishedDayStatus.ok,
            games: item.value!,
            fetchedAt: fetchedAt,
          );
        } else if (prev != null && prev.status == FinishedDayStatus.ok) {
          // Keep previously loaded games if a background poll fails.
          _finishedCache[key] = CbbScoreboardDay(
            day: item.key,
            status: FinishedDayStatus.ok,
            games: prev.games,
            fetchedAt: fetchedAt,
          );
        } else {
          _finishedCache[key] = CbbScoreboardDay(
            day: item.key,
            status: FinishedDayStatus.error,
            games: const [],
            fetchedAt: fetchedAt,
          );
        }
      }
      _safeNotify();
    } finally {
      for (final day in toFetch) {
        _finishedInFlightKeys.remove('$slug:$day');
      }
    }
  }

  void _invalidateAnalysedCache() {
    _cachedTeamsLeague = null;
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
    _finishedTimer?.cancel();
    if (_ownsRepository) {
      _repository.dispose();
    }
    super.dispose();
  }
}
