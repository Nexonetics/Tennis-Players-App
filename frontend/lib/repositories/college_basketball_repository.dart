/// Repository coordinating the bundled snapshot, remote backend snapshot,
/// admin refresh endpoint, and live ESPN scoreboard feed for College Basketball.
library;

import '../models/college_basketball.dart';
import '../services/cbb_live_scores_service.dart';
import '../services/college_basketball_service.dart';

class CollegeBasketballRepository {
  final CollegeBasketballService _service;
  final CbbLiveScoresService _liveScoresService;
  final bool _ownsServices;

  CollegeBasketballData? _cachedData;

  CollegeBasketballRepository({
    CollegeBasketballService? service,
    CbbLiveScoresService? liveScoresService,
  })  : _service = service ?? CollegeBasketballService(),
        _liveScoresService = liveScoresService ?? CbbLiveScoresService(),
        _ownsServices = service == null && liveScoresService == null;

  static int _snapshotMillis(CollegeBasketballData? data) {
    return data?.generatedDateTime?.millisecondsSinceEpoch ?? 0;
  }

  /// Fetches the bundled JSON snapshot and the live backend snapshot in
  /// parallel, returning whichever is newer (matching `web/src/lib/localDataService.ts`).
  Future<CollegeBasketballData?> getLatestData({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh && _cachedData != null) {
      return _cachedData;
    }

    final results = await Future.wait<CollegeBasketballData?>([
      _service.loadFromAsset(),
      _service.fetchFromBackend(),
    ]);

    final bundled = results[0];
    final live = results[1];

    CollegeBasketballData? newest =
        _snapshotMillis(live) > _snapshotMillis(bundled) ? live : bundled;
    if (_snapshotMillis(_cachedData) > _snapshotMillis(newest)) {
      newest = _cachedData;
    }

    if (newest != null) {
      _cachedData = newest;
    }
    return _cachedData;
  }

  Future<CollegeBasketballData> refreshOdds(String adminKey) async {
    final fresh = await _service.refreshOdds(adminKey);
    _cachedData = fresh;
    return fresh;
  }

  Future<List<EspnCbbGame>> fetchScoreboard(String slug, String day) {
    return _liveScoresService.fetchScoreboard(slug, day);
  }

  void dispose() {
    if (_ownsServices) {
      _service.dispose();
      _liveScoresService.dispose();
    }
  }
}
