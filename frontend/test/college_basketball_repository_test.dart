import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:frontend/repositories/college_basketball_repository.dart';
import 'package:frontend/services/cbb_live_scores_service.dart';
import 'package:frontend/services/college_basketball_service.dart';

class _FakeAssetBundle extends CachingAssetBundle {
  final String? payload;
  _FakeAssetBundle(this.payload);

  @override
  Future<ByteData> load(String key) async {
    if (payload == null) {
      throw Exception('Asset not found: $key');
    }
    final bytes = Uint8List.fromList(utf8.encode(payload!));
    return ByteData.sublistView(bytes);
  }
}

String _snapshotJson(String generatedAt, {String season = '2026-27'}) {
  return jsonEncode({
    'generated_at': generatedAt,
    'odds_pulled_at': generatedAt,
    'sources': {'odds': 'The Odds API', 'records': 'ESPN'},
    'regions': 'us',
    'markets': ['h2h', 'spreads', 'totals'],
    'leagues': {
      'men': {
        'title': "NCAA Men's Basketball",
        'season': season,
        'odds_sport_key': 'basketball_ncaab',
        'records_updated_at': generatedAt,
        'odds_updated_at': generatedAt,
        'odds_status': 'ok',
        'games': [],
        'unmatched_teams': [],
        'teams': [],
      },
    },
  });
}

void main() {
  group('CollegeBasketballRepository', () {
    test('prefers remote backend data when generated_at is newer', () async {
      final client = MockClient((request) async {
        expect(request.url.path, '/college-basketball');
        return http.Response(
          _snapshotJson('2026-12-02T10:30:00Z', season: 'Remote-Newer'),
          200,
        );
      });
      final service = CollegeBasketballService(
        baseUrl: 'https://example.test',
        client: client,
        bundle: _FakeAssetBundle(
          _snapshotJson('2026-11-26T09:14:28Z', season: 'Bundled-Older'),
        ),
      );
      final repo = CollegeBasketballRepository(
        service: service,
        liveScoresService: CbbLiveScoresService(client: client),
      );

      final data = await repo.getLatestData();
      expect(data, isNotNull);
      expect(data!.men!.season, 'Remote-Newer');
    });

    test('prefers bundled asset when bundled generated_at is newer', () async {
      final client = MockClient((_) async {
        return http.Response(
          _snapshotJson('2026-11-20T00:00:00Z', season: 'Remote-Older'),
          200,
        );
      });
      final service = CollegeBasketballService(
        baseUrl: 'https://example.test',
        client: client,
        bundle: _FakeAssetBundle(
          _snapshotJson('2026-12-01T10:30:00Z', season: 'Bundled-Newer'),
        ),
      );
      final repo = CollegeBasketballRepository(
        service: service,
        liveScoresService: CbbLiveScoresService(client: client),
      );

      final data = await repo.getLatestData();
      expect(data, isNotNull);
      expect(data!.men!.season, 'Bundled-Newer');
    });

    test('falls back to bundled asset when backend fails', () async {
      final client = MockClient((_) async => http.Response('error', 502));
      final service = CollegeBasketballService(
        baseUrl: 'https://example.test',
        client: client,
        bundle: _FakeAssetBundle(
          _snapshotJson('2026-11-26T09:14:28Z', season: 'Bundled'),
        ),
      );
      final repo = CollegeBasketballRepository(
        service: service,
        liveScoresService: CbbLiveScoresService(client: client),
      );

      final data = await repo.getLatestData();
      expect(data, isNotNull);
      expect(data!.men!.season, 'Bundled');
    });

    test('falls back to backend when asset is missing', () async {
      final client = MockClient((_) async {
        return http.Response(
          _snapshotJson('2026-12-01T10:30:00Z', season: 'RemoteOnly'),
          200,
        );
      });
      final service = CollegeBasketballService(
        baseUrl: 'https://example.test',
        client: client,
        bundle: _FakeAssetBundle(null),
      );
      final repo = CollegeBasketballRepository(
        service: service,
        liveScoresService: CbbLiveScoresService(client: client),
      );

      final data = await repo.getLatestData();
      expect(data, isNotNull);
      expect(data!.men!.season, 'RemoteOnly');
    });

    test('refreshOdds sends X-Admin-Key and handles 401 and 502 errors', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/college-basketball/refresh');
        final key = request.headers['X-Admin-Key'];
        if (key == 'secret') {
          return http.Response(
            jsonEncode({
              ...jsonDecode(_snapshotJson('2026-12-02T11:00:00Z')),
              'odds_api_credits': {'remaining': 420, 'used': 80},
            }),
            200,
          );
        }
        if (key == 'upstream-fail') {
          return http.Response(
            jsonEncode({'detail': 'ODDS_API_KEY is not configured on the server'}),
            502,
          );
        }
        return http.Response(
          jsonEncode({'detail': 'Wrong or missing admin password'}),
          401,
        );
      });
      final service = CollegeBasketballService(
        baseUrl: 'https://example.test',
        client: client,
        bundle: _FakeAssetBundle(null),
      );
      final repo = CollegeBasketballRepository(
        service: service,
        liveScoresService: CbbLiveScoresService(client: client),
      );

      await expectLater(
        repo.refreshOdds('wrong'),
        throwsA(isA<AdminAuthException>()),
      );
      await expectLater(
        repo.refreshOdds('upstream-fail'),
        throwsA(isA<CollegeBasketballException>()),
      );

      final fresh = await repo.refreshOdds('secret');
      expect(fresh.oddsApiCredits?.remaining, 420);
    });
  });
}
