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
import '../domain/kalshi_analysis.dart';
import '../models/college_basketball.dart';
import '../models/kalshi.dart';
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
const Duration kKalshiPollInterval = Duration(seconds: 60);

enum CbbTab { games, teams }

enum CbbGamesSubTab { upcoming, live, finished, upsets, mismatch }

enum FinishedDayStatus { loading, ok, error }

enum CbbGameFilter {
  all('All games'),
  leans('With a lean'),
  upsets('Upset watch'),
  kalshi('Kalshi disagrees');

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

class UpsetGameEntry {
  final CbbGame game;
  final CbbGamePrediction? prediction;
  final CbbLiveScore live;
  final CbbUpset upset;

  const UpsetGameEntry({
    required this.game,
    required this.prediction,
    required this.live,
    required this.upset,
  });
}

class MismatchGameEntry {
  final CbbGame game;
  final CbbRecordOddsMismatch mismatch;
  final CbbLiveScore? live;
  final CbbGamePrediction? prediction;
  final bool started;

  const MismatchGameEntry({
    required this.game,
    required this.mismatch,
    required this.live,
    required this.prediction,
    required this.started,
  });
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

  OddsSport _sport = OddsSport.collegeBasketball;
  OddsSport get sport => _sport;

  bool get isTennis => _sport.isTennis;
  bool get hasGenderToggle => _sport.hasGenderToggle;

  final Map<OddsSport, CollegeBasketballData> _dataBySport = {};
  final Map<OddsSport, String?> _loadErrorBySport = {};
  final Set<OddsSport> _loadedSports = {};

  CollegeBasketballData? get data => _dataBySport[_sport];

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  bool get hasAttemptedLoad => _loadedSports.contains(_sport);

  bool _isRefreshing = false;
  bool get isRefreshing => _isRefreshing;

  bool _isRefreshingUpsets = false;
  bool get isRefreshingUpsets => _isRefreshingUpsets;

  String? get loadError => _loadErrorBySport[_sport];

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

  final Map<OddsSport, KalshiPrices> _kalshiBySport = {};
  final Map<String, KalshiGameDetail?> _kalshiDetailCache = {};
  final Set<String> _kalshiDetailLoading = {};
  final Set<String> _kalshiDetailRequested = {};
  KalshiTennisBoard? _kalshiTennisBoard;
  bool _isLoadingKalshiTennis = false;
  String? _kalshiTennisError;

  bool _isScreenActive = false;
  bool _livePollInFlight = false;
  bool _kalshiPollInFlight = false;
  Timer? _liveTimer;
  Timer? _finishedTimer;
  Timer? _kalshiTimer;
  bool _isDisposed = false;

  KalshiTennisBoard? get kalshiTennisBoard => _kalshiTennisBoard;
  bool get isLoadingKalshiTennis => _isLoadingKalshiTennis;
  String? get kalshiTennisError => _kalshiTennisError;

  String get activeLeagueKey {
    switch (_sport) {
      case OddsSport.collegeBasketball:
        return _gender == CbbGender.women ? 'women' : 'men';
      case OddsSport.tennis:
        return _gender == CbbGender.women ? 'wta' : 'atp';
      case OddsSport.nba:
        return 'nba';
      case OddsSport.nfl:
        return 'nfl';
      case OddsSport.kalshiTennis:
        return '';
    }
  }

  Map<String, KalshiGame> get activeKalshiGames =>
      _kalshiBySport[_sport]?.leagues[activeLeagueKey] ?? const {};

  KalshiGame? kalshiGameFor(String gameId) => activeKalshiGames[gameId];

  KalshiGameDetail? kalshiDetailFor(String gameId) =>
      _kalshiDetailCache['${_sport.slug}:$gameId'];

  bool hasKalshiDetailLoaded(String gameId) =>
      _kalshiDetailCache.containsKey('${_sport.slug}:$gameId');

  bool isKalshiDetailLoading(String gameId) =>
      _kalshiDetailLoading.contains('${_sport.slug}:$gameId');

  // Cached derived views for active league/now
  CbbLeague? _cachedTeamsLeague;
  Map<String, CbbTeam> _cachedTeamsById = const {};
  CbbLeague? _cachedAnalysedLeague;
  DateTime? _cachedAnalysedNow;
  List<AnalysedCbbGame> _cachedAnalysed = const [];

  CbbLeague? get activeLeague => data?.leagueForSport(_sport, _gender);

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
    final settings = CbbModelSettings.forSportKey(league.oddsSportKey);
    final cutoff =
        _now.subtract(const Duration(hours: kHideGamesStartedHoursAgo));

    final result = <AnalysedCbbGame>[];
    for (final game in league.games) {
      final tipoff = game.commenceDateTime;
      if (tipoff == null || !tipoff.isAfter(cutoff)) continue;
      final prediction =
          predictGame(game, teamsById: teams, settings: settings);
      final started = !tipoff.isAfter(_now);
      final leans = prediction != null && !started
          ? describeLeans(game, prediction)
          : const <CbbLeanItem>[];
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

  bool _isInPlay(AnalysedCbbGame a) {
    final state = _liveScores[a.game.id]?.state;
    return state == CbbLiveState.live || (a.started && state == null);
  }

  List<AnalysedCbbGame> get _notFinalGames => analysedGames
      .where((a) => _liveScores[a.game.id]?.state != CbbLiveState.finalState)
      .toList();

  /// Active odds-board games not yet started or marked live/final.
  List<AnalysedCbbGame> get upcomingGames =>
      _notFinalGames.where((a) => !_isInPlay(a)).toList();

  /// Active odds-board games currently in play (started or ESPN live).
  List<AnalysedCbbGame> get liveGames =>
      _notFinalGames.where(_isInPlay).toList();

  /// Number of recent odds-board games moved to the Finished tab.
  int get finishedBoardCount => analysedGames.length - _notFinalGames.length;

  Map<CbbGameFilter, int> get filterCounts {
    final upcoming = upcomingGames;
    final kalshiGames = activeKalshiGames;
    return {
      CbbGameFilter.all: upcoming.length,
      CbbGameFilter.leans: upcoming.where((a) => a.leans.isNotEmpty).length,
      CbbGameFilter.upsets:
          upcoming.where((a) => a.prediction?.recordsDisagree == true).length,
      CbbGameFilter.kalshi: upcoming
          .where((a) => kalshiDisagrees(a.game, kalshiGames[a.game.id], a.started))
          .length,
    };
  }

  List<AnalysedCbbGame> get visibleGames {
    final isLiveTab = _gamesSubTab == CbbGamesSubTab.live;
    final base = isLiveTab ? liveGames : upcomingGames;
    final kalshiGames = activeKalshiGames;

    final list = isLiveTab
        ? List<AnalysedCbbGame>.from(base)
        : base.where((a) {
            switch (_filter) {
              case CbbGameFilter.all:
                return true;
              case CbbGameFilter.leans:
                return a.leans.isNotEmpty;
              case CbbGameFilter.upsets:
                return a.prediction?.recordsDisagree == true;
              case CbbGameFilter.kalshi:
                return kalshiDisagrees(
                  a.game,
                  kalshiGames[a.game.id],
                  a.started,
                );
            }
          }).toList();

    int isLiveUpset(AnalysedCbbGame a) =>
        findUpset(a.prediction, _liveScores[a.game.id])?.kind ==
                CbbUpsetKind.live
            ? 1
            : 0;
    int isLiveScore(AnalysedCbbGame a) =>
        _liveScores[a.game.id]?.state == CbbLiveState.live ? 1 : 0;

    list.sort((a, b) {
      final upsetCmp = isLiveUpset(b).compareTo(isLiveUpset(a));
      if (upsetCmp != 0) return upsetCmp;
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

  /// Upcoming/live ESPN games (next 3 Eastern days) that aren't on the odds board.
  List<EspnCbbGame> get noLinesGames {
    final league = activeLeague;
    if (league == null) return const [];
    final slug = scoreboardSlug(league.oddsSportKey);
    final days = upcomingEspnDays(3, _now);
    final open = <EspnCbbGame>[];
    for (final day in days) {
      final cached = _finishedCache['$slug:$day'];
      if (cached == null) continue;
      for (final g in cached.games) {
        if (g.isPre || g.state == CbbLiveState.live) {
          open.add(g);
        }
      }
    }
    if (open.isEmpty) return const [];
    final onBoard = <String>{
      for (final g in league.games)
        if (findEspnGame(g, open)?.id case final id?) id,
    };
    final out = open.where((g) => !onBoard.contains(g.id)).toList();
    out.sort((a, b) {
      final da = DateTime.tryParse(a.startsAt)?.millisecondsSinceEpoch ?? 0;
      final db = DateTime.tryParse(b.startsAt)?.millisecondsSinceEpoch ?? 0;
      return da.compareTo(db);
    });
    return out;
  }

  List<UpsetGameEntry> get _allUpsets {
    final league = activeLeague;
    if (league == null) return const [];
    final slug = scoreboardSlug(league.oddsSportKey);
    final days = recentEspnDays(kFinishedInitialDays, _now);
    final espnGames = <EspnCbbGame>[
      for (final day in days)
        ...?_finishedCache['$slug:$day']?.games,
    ];
    final teams = teamsById;
    final settings = CbbModelSettings.forSportKey(league.oddsSportKey);
    final entries = <UpsetGameEntry>[];
    for (final game in league.games) {
      final live = findCbbScore(game, espnGames);
      if (live == null) continue;
      final prediction =
          predictGame(game, teamsById: teams, settings: settings);
      final upset = findUpset(prediction, live);
      if (upset != null) {
        entries.add(
          UpsetGameEntry(
            game: game,
            prediction: prediction,
            live: live,
            upset: upset,
          ),
        );
      }
    }
    entries.sort((a, b) {
      final da =
          DateTime.tryParse(a.game.commenceTime)?.millisecondsSinceEpoch ?? 0;
      final db =
          DateTime.tryParse(b.game.commenceTime)?.millisecondsSinceEpoch ?? 0;
      return db.compareTo(da);
    });
    return entries;
  }

  List<UpsetGameEntry> get liveUpsets =>
      _allUpsets.where((u) => u.upset.kind == CbbUpsetKind.live).toList();

  List<UpsetGameEntry> get finalUpsets =>
      _allUpsets.where((u) => u.upset.kind == CbbUpsetKind.finalState).toList();

  bool get upsetsLoading {
    final league = activeLeague;
    if (league == null) return false;
    final slug = scoreboardSlug(league.oddsSportKey);
    final days = recentEspnDays(kFinishedInitialDays, _now);
    return days.any((day) {
      final cached = _finishedCache['$slug:$day'];
      return cached == null || cached.status == FinishedDayStatus.loading;
    });
  }

  DateTime? get upsetsUpdatedAt {
    final league = activeLeague;
    if (league == null) return null;
    final slug = scoreboardSlug(league.oddsSportKey);
    final days = recentEspnDays(kFinishedInitialDays, _now);
    DateTime? oldest;
    for (final day in days) {
      final t = _finishedCache['$slug:$day']?.fetchedAt;
      if (t == null) return null;
      if (oldest == null || t.isBefore(oldest)) oldest = t;
    }
    return oldest;
  }

  ({
    List<MismatchGameEntry> live,
    List<MismatchGameEntry> upcoming,
    List<MismatchGameEntry> finalGames,
    int betterRecordWins,
  }) get mismatchGroups {
    final league = activeLeague;
    if (league == null) {
      return (
        live: const [],
        upcoming: const [],
        finalGames: const [],
        betterRecordWins: 0,
      );
    }
    final teams = teamsById;
    final settings = CbbModelSettings.forSportKey(league.oddsSportKey);
    final cutoff =
        _now.subtract(const Duration(hours: kHideGamesStartedHoursAgo));
    final sortedGames = [...league.games]
      ..sort((a, b) => a.commenceTime.compareTo(b.commenceTime));

    final liveList = <MismatchGameEntry>[];
    final upcomingList = <MismatchGameEntry>[];
    final finalList = <MismatchGameEntry>[];

    for (final game in sortedGames) {
      final mismatch = findRecordOddsMismatch(game);
      if (mismatch == null) continue;
      final live = _liveScores[game.id];
      final tipoff = game.commenceDateTime;
      final started = tipoff != null && !tipoff.isAfter(_now);
      final entry = MismatchGameEntry(
        game: game,
        mismatch: mismatch,
        live: live,
        prediction: predictGame(game, teamsById: teams, settings: settings),
        started: started,
      );
      if (live?.state == CbbLiveState.finalState) {
        finalList.add(entry);
      } else if (live?.state == CbbLiveState.live) {
        liveList.add(entry);
      } else if (tipoff != null &&
          tipoff.isAfter(cutoff) &&
          live?.state != CbbLiveState.off) {
        upcomingList.add(entry);
      }
    }

    final reversedFinal = finalList.reversed.toList();
    final wins = reversedFinal
        .where((e) => e.live?.winner == e.mismatch.side)
        .length;
    return (
      live: liveList,
      upcoming: upcomingList,
      finalGames: reversedFinal,
      betterRecordWins: wins,
    );
  }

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
            prediction: predictGame(
              game,
              teamsById: teams,
              settings: CbbModelSettings.forSportKey(league.oddsSportKey),
            ),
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
    final targetSport = _sport;
    if (targetSport.isKalshiTennis) {
      _loadedSports.add(targetSport);
      await loadKalshiTennis();
      return;
    }
    if (_isLoading || _loadedSports.contains(targetSport)) return;
    _isLoading = true;
    _loadErrorBySport[targetSport] = null;
    _safeNotify();

    try {
      final loaded = await _repository.getLatestData(sport: targetSport);
      if (loaded != null) {
        _dataBySport[targetSport] = loaded;
      }
      _now = _nowProvider().toUtc();
      _invalidateAnalysedCache();
    } catch (e) {
      _loadErrorBySport[targetSport] = e.toString();
    } finally {
      _loadedSports.add(targetSport);
      _isLoading = false;
      _safeNotify();
    }

    if (_isScreenActive && _sport == targetSport) {
      await pollLiveScores(forceBuildMap: true);
      _triggerScoreboardPollsForActiveTab();
      unawaited(pollKalshi());
    }
  }

  Future<void> refreshFromBackend() async {
    final targetSport = _sport;
    if (targetSport.isKalshiTennis) {
      await loadKalshiTennis(force: true);
      return;
    }
    if (_isLoading) return;
    _loadErrorBySport[targetSport] = null;
    try {
      final loaded = await _repository.getLatestData(
        sport: targetSport,
        forceRefresh: true,
      );
      if (loaded != null) {
        _dataBySport[targetSport] = loaded;
      }
      _now = _nowProvider().toUtc();
      _invalidateAnalysedCache();
    } catch (e) {
      _loadErrorBySport[targetSport] = e.toString();
    }
    _safeNotify();
    await Future.wait([
      pollLiveScores(forceDue: true, forceBuildMap: true),
      pollKalshi(),
    ]);
    _triggerScoreboardPollsForActiveTab();
  }

  Future<bool> fetchLatestOdds(String adminKey) async {
    final trimmed = adminKey.trim();
    if (trimmed.isEmpty || _isRefreshing) return false;

    final targetSport = _sport;
    _isRefreshing = true;
    _refreshNotice = null;
    _safeNotify();

    try {
      final fresh =
          await _repository.refreshOdds(trimmed, sport: targetSport);
      _sessionAdminKey = trimmed;
      _dataBySport[targetSport] = fresh;
      _loadedSports.add(targetSport);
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
      await Future.wait([
        pollLiveScores(forceDue: true, forceBuildMap: true),
        pollKalshi(),
      ]);
      _triggerScoreboardPollsForActiveTab();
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

  void setSport(OddsSport next) {
    if (_sport == next) return;
    _sport = next;
    _standingsConference = 'All';
    _standingsLimit = kStandingsPageSize;
    _standingsQuery = '';
    _finishedDayCount = kFinishedInitialDays;
    _finishedQuery = '';
    _refreshNotice = null;
    _liveScores = const {};
    if (_filter == CbbGameFilter.kalshi) {
      _filter = CbbGameFilter.all;
    }
    _invalidateAnalysedCache();
    _safeNotify();

    if (!_loadedSports.contains(next)) {
      unawaited(loadInitialData());
    } else if (_isScreenActive) {
      _syncPollingTimers();
      if (next.isKalshiTennis) {
        unawaited(loadKalshiTennis());
      } else {
        unawaited(pollLiveScores(forceBuildMap: true));
        unawaited(pollKalshi());
        _triggerScoreboardPollsForActiveTab();
      }
    } else if (!next.isKalshiTennis) {
      _triggerScoreboardPollsForActiveTab();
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
    if (!_isScreenActive) {
      _triggerScoreboardPollsForActiveTab();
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

  Future<void> refreshUpsets() async {
    if (_isRefreshingUpsets) return;
    _isRefreshingUpsets = true;
    _safeNotify();
    try {
      await pollFinishedGames(
        onlyDueOrMissing: false,
        maxDays: kFinishedInitialDays,
      );
    } finally {
      _isRefreshingUpsets = false;
      _safeNotify();
    }
  }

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
    }
    _triggerScoreboardPollsForActiveTab();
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

  void _triggerScoreboardPollsForActiveTab() {
    if (_sport.isKalshiTennis || _tab != CbbTab.games) return;
    if (_gamesSubTab == CbbGamesSubTab.finished) {
      unawaited(pollFinishedGames(onlyDueOrMissing: true));
    } else if (_gamesSubTab == CbbGamesSubTab.upsets) {
      unawaited(
        pollFinishedGames(
          onlyDueOrMissing: true,
          maxDays: kFinishedInitialDays,
        ),
      );
    } else if (_gamesSubTab == CbbGamesSubTab.upcoming ||
        _gamesSubTab == CbbGamesSubTab.live) {
      unawaited(_pollUpcomingScoreboardDays());
    }
  }

  void _syncPollingTimers() {
    if (!_isScreenActive || _isDisposed) {
      _liveTimer?.cancel();
      _liveTimer = null;
      _finishedTimer?.cancel();
      _finishedTimer = null;
      _kalshiTimer?.cancel();
      _kalshiTimer = null;
      return;
    }

    if (!_sport.isKalshiTennis) {
      if (_liveTimer == null) {
        _liveTimer = Timer.periodic(
          kLiveRefreshInterval,
          (_) => unawaited(pollLiveScores()),
        );
        unawaited(pollLiveScores(forceBuildMap: true));
      }

      final needsScoreboardTimer = _tab == CbbTab.games &&
          (_gamesSubTab == CbbGamesSubTab.finished ||
              _gamesSubTab == CbbGamesSubTab.upsets ||
              _gamesSubTab == CbbGamesSubTab.upcoming ||
              _gamesSubTab == CbbGamesSubTab.live);
      if (needsScoreboardTimer) {
        _finishedTimer ??= Timer.periodic(
          kFinishedRefreshInterval,
          (_) => _triggerScoreboardPollsForActiveTab(),
        );
        _triggerScoreboardPollsForActiveTab();
      } else {
        _finishedTimer?.cancel();
        _finishedTimer = null;
      }
    } else {
      _liveTimer?.cancel();
      _liveTimer = null;
      _finishedTimer?.cancel();
      _finishedTimer = null;
    }

    if (_kalshiTimer == null) {
      _kalshiTimer = Timer.periodic(
        kKalshiPollInterval,
        (_) => unawaited(_pollActiveKalshi()),
      );
      unawaited(_pollActiveKalshi());
    }
  }

  Future<void> _pollActiveKalshi() async {
    if (_sport.isKalshiTennis) {
      await loadKalshiTennis(silent: true);
    } else {
      await pollKalshi();
    }
  }

  Future<void> pollKalshi() async {
    final targetSport = _sport;
    if (targetSport.isKalshiTennis || _kalshiPollInFlight || _isDisposed) return;
    _kalshiPollInFlight = true;
    try {
      final prices = await _repository.fetchKalshiPrices(targetSport);
      if (prices != null && !_isDisposed) {
        _kalshiBySport[targetSport] = prices;
        _safeNotify();
      }
    } finally {
      _kalshiPollInFlight = false;
    }
  }

  Future<void> loadKalshiTennis({bool force = false, bool silent = false}) async {
    if (_isLoadingKalshiTennis || _isDisposed) return;
    if (!force && !silent && _kalshiTennisBoard != null) return;
    if (!silent) {
      _isLoadingKalshiTennis = true;
      _kalshiTennisError = null;
      _safeNotify();
    }
    try {
      final board = await _repository.fetchKalshiTennis();
      if (_isDisposed) return;
      if (board != null) {
        _kalshiTennisBoard = board;
        _kalshiTennisError = null;
      } else if (_kalshiTennisBoard == null) {
        _kalshiTennisError = "Couldn't reach Kalshi. Retrying every minute.";
      }
    } catch (e) {
      if (_kalshiTennisBoard == null) {
        _kalshiTennisError = "Couldn't reach Kalshi. Retrying every minute.";
      }
    } finally {
      _isLoadingKalshiTennis = false;
      _safeNotify();
    }
  }

  Future<KalshiGameDetail?> loadKalshiGameDetail(String gameId) async {
    final targetSport = _sport;
    if (targetSport.isKalshiTennis) return null;
    final cacheKey = '${targetSport.slug}:$gameId';
    if (_kalshiDetailRequested.contains(cacheKey)) {
      return _kalshiDetailCache[cacheKey];
    }
    if (_kalshiDetailLoading.contains(cacheKey)) return null;

    _kalshiDetailLoading.add(cacheKey);
    _safeNotify();
    try {
      final detail = await _repository.fetchKalshiGameDetail(targetSport, gameId);
      _kalshiDetailCache[cacheKey] = detail;
      _kalshiDetailRequested.add(cacheKey);
      return detail;
    } finally {
      _kalshiDetailLoading.remove(cacheKey);
      _safeNotify();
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
      final hasHome =
          (game.home.teamId?.isNotEmpty ?? false) || game.home.name.isNotEmpty;
      final hasAway =
          (game.away.teamId?.isNotEmpty ?? false) || game.away.name.isNotEmpty;
      if (!hasHome || !hasAway) continue;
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

  Future<void> _pollUpcomingScoreboardDays() async {
    if (_isDisposed) return;
    final league = activeLeague;
    if (league == null) return;
    final slug = scoreboardSlug(league.oddsSportKey);
    final current = _nowProvider().toUtc();
    final days = upcomingEspnDays(3, current);
    await _pollScoreboardDays(slug, days, current, onlyDueOrMissing: true);
  }

  Future<void> pollFinishedGames({
    bool onlyDueOrMissing = false,
    int? maxDays,
  }) async {
    if (_isDisposed) return;
    final league = activeLeague;
    if (league == null) return;

    final slug = scoreboardSlug(league.oddsSportKey);
    final current = _nowProvider().toUtc();
    final days = recentEspnDays(maxDays ?? _finishedDayCount, current);
    await _pollScoreboardDays(
      slug,
      days,
      current,
      onlyDueOrMissing: onlyDueOrMissing,
    );
  }

  Future<void> _pollScoreboardDays(
    String slug,
    List<String> days,
    DateTime current, {
    required bool onlyDueOrMissing,
  }) async {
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
    _kalshiTimer?.cancel();
    if (_ownsRepository) {
      _repository.dispose();
    }
    super.dispose();
  }
}
