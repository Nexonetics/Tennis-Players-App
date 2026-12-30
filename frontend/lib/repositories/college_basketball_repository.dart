/// Repository coordinating the bundled snapshot, remote backend snapshot,
/// admin refresh endpoint, and live ESPN scoreboard feed for College Basketball.
library;

import '../models/college_basketball.dart';
import '../models/kalshi.dart';
import '../services/cbb_live_scores_service.dart';
import '../services/college_basketball_service.dart';

class CollegeBasketballRepository {
  final CollegeBasketballService _service;
  final CbbLiveScoresService _liveScoresService;
  final bool _ownsServices;

  final Map<OddsSport, CollegeBasketballData> _cachedBySport = {};

  CollegeBasketballRepository({
    CollegeBasketballService? service,
    CbbLiveScoresService? liveScoresService,
  })  : _service = service ?? CollegeBasketballService(),
        _liveScoresService = liveScoresService ?? CbbLiveScoresService(),
        _ownsServices = service == null && liveScoresService == null;

  static int _snapshotMillis(CollegeBasketballData? data) {
    return data?.generatedDateTime?.millisecondsSinceEpoch ?? 0;
  }

  /// Fetches the bundled JSON snapshot (for college basketball) and the live
  /// backend snapshot, returning whichever is newer.
  Future<CollegeBasketballData?> getLatestData({
    OddsSport sport = OddsSport.collegeBasketball,
    bool forceRefresh = false,
  }) async {
    if (sport.isKalshiTennis) return null;
    final cached = _cachedBySport[sport];
    if (!forceRefresh && cached != null) {
      return cached;
    }

    if (!sport.isCollege) {
      final live = await _service.fetchOddsForSport(sport);
      if (live != null && _snapshotMillis(live) >= _snapshotMillis(cached)) {
        _cachedBySport[sport] = live;
      }
      return _cachedBySport[sport];
    }

    final results = await Future.wait<CollegeBasketballData?>([
      _service.loadFromAsset(),
      _service.fetchFromBackend(),
    ]);

    final bundled = results[0];
    final live = results[1];

    CollegeBasketballData? newest =
        _snapshotMillis(live) > _snapshotMillis(bundled) ? live : bundled;
    if (_snapshotMillis(cached) > _snapshotMillis(newest)) {
      newest = cached;
    }

    if (newest != null) {
      _cachedBySport[sport] = newest;
    }
    return _cachedBySport[sport];
  }

  Future<CollegeBasketballData> refreshOdds(
    String adminKey, {
    OddsSport sport = OddsSport.collegeBasketball,
  }) async {
    final fresh = await _service.refreshOdds(adminKey, sport: sport);
    _cachedBySport[sport] = fresh;
    return fresh;
  }

  Future<List<EspnCbbGame>> fetchScoreboard(String slug, String day) {
    return _liveScoresService.fetchScoreboard(slug, day);
  }

  Future<KalshiPrices?> fetchKalshiPrices(OddsSport sport) {
    return _service.fetchKalshiPrices(sport);
  }

  Future<KalshiGameDetail?> fetchKalshiGameDetail(
    OddsSport sport,
    String gameId,
  ) {
    return _service.fetchKalshiGameDetail(sport, gameId);
  }

  Future<KalshiTennisBoard?> fetchKalshiTennis() {
    return _service.fetchKalshiTennis();
  }

  void dispose() {
    if (_ownsServices) {
      _service.dispose();
      _liveScoresService.dispose();
    }
  }
}
