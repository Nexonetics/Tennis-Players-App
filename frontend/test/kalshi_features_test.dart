import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/domain/cbb_model.dart';
import 'package:frontend/domain/kalshi_analysis.dart';
import 'package:frontend/models/college_basketball.dart';
import 'package:frontend/models/kalshi.dart';
import 'package:frontend/providers/college_basketball_provider.dart';
import 'package:frontend/repositories/college_basketball_repository.dart';
import 'package:frontend/services/cbb_live_scores_service.dart';
import 'package:frontend/widgets/cbb/cbb_kalshi_panel.dart';
import 'package:frontend/widgets/cbb/kalshi_tennis_view.dart';

class _FakeKalshiRepository extends CollegeBasketballRepository {
  final KalshiTennisBoard? tennisBoard;

  _FakeKalshiRepository({this.tennisBoard});

  @override
  Future<CollegeBasketballData?> getLatestData({
    OddsSport sport = OddsSport.collegeBasketball,
    bool forceRefresh = false,
  }) async =>
      null;

  @override
  Future<KalshiTennisBoard?> fetchKalshiTennis() async => tennisBoard;

  @override
  Future<KalshiPrices?> fetchKalshiPrices(OddsSport sport) async => null;

  @override
  Future<KalshiGameDetail?> fetchKalshiGameDetail(
    OddsSport sport,
    String gameId,
  ) async =>
      null;

  @override
  Future<List<EspnCbbGame>> fetchScoreboard(String slug, String day) async =>
      const [];
}

CbbGame _sampleGame() {
  return CbbGame.fromJson({
    'id': 'g1',
    'commence_time': '2026-12-30T20:00:00Z',
    'home': {'name': 'Duke Blue Devils', 'short_name': 'Duke'},
    'away': {'name': 'Kansas Jayhawks', 'short_name': 'Kansas'},
    'fair_win_prob': {'home': 0.50, 'away': 0.50},
    'consensus_spread': {'home': -4.5, 'away': 4.5},
    'consensus_total': 150.5,
    'best_moneyline': {},
    'books': [],
  });
}

KalshiGame _sampleKalshiGame({String status = 'open'}) {
  return KalshiGame.fromJson({
    'event': 'KXNCAAMB-26DEC30-DUKE-KU',
    'code': 'DUKE-KU',
    'url': 'https://kalshi.com/markets/test',
    'status': status,
    'winner': status == 'final' ? 'home' : null,
    'home': {'name': 'Duke', 'prob': 0.62, 'ask': 0.63},
    'away': {'name': 'Kansas', 'prob': 0.38, 'ask': 0.39},
    'pregame': {'home': 0.60, 'away': 0.40},
    'spread': [
      ['home', 2.5, 0.70],
      ['home', 6.5, 0.40],
    ],
    'total': [
      [148.5, 0.72],
      [152.5, 0.52],
    ],
    'props': 2,
    'futures': {'label': 'Title odds', 'home': 0.14, 'away': 0.08},
  });
}

void main() {
  group('Kalshi analysis math', () {
    test('kalshiProbAt interpolates and bounds correctly', () {
      const pts = [
        KalshiPoint(2.5, 0.70),
        KalshiPoint(6.5, 0.30),
      ];
      expect(kalshiProbAt(pts, 2.5), closeTo(0.70, 1e-9));
      expect(kalshiProbAt(pts, 4.5), closeTo(0.50, 1e-9));
      expect(kalshiProbAt(pts, 1.5), isNull);
      expect(kalshiProbAt(pts, 7.5), isNull);
    });

    test('kalshiLineAtHalf finds 50% crossing rounded to half point', () {
      const pts = [
        KalshiPoint(148.5, 0.70),
        KalshiPoint(152.5, 0.30),
      ];
      expect(kalshiLineAtHalf(pts), 150.5);
    });

    test('analyseKalshiGame detects win, spread, and total disagreements', () {
      final game = _sampleGame();
      final k = _sampleKalshiGame();
      final view = analyseKalshiGame(game, k, false);
      expect(view.reasons.length, greaterThanOrEqualTo(2));
      expect(kalshiDisagrees(game, k, false), isTrue);
      // Disagreements are pre-game only
      expect(kalshiDisagrees(game, k, true), isFalse);
    });
  });

  group('Kalshi widgets', () {
    testWidgets('CbbKalshiMarketSection renders prices, rows, chart and props',
        (tester) async {
      final game = _sampleGame();
      final kalshi = _sampleKalshiGame();
      final detail = KalshiGameDetail.fromJson({
        'tipoff': 1700001000,
        'history': [
          [1700000000, 0.55],
          [1700000500, 0.58],
        ],
        'live': [
          [1700001200, 0.62],
        ],
        'props': [
          {
            'category': 'Points',
            'players': [
              {
                'name': 'Cooper Flagg',
                'lines': [
                  ['15+ pts', 15, 0.74],
                  ['20+ pts', 20, 0.45],
                ],
              },
            ],
          },
        ],
      });

      var loadedCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CbbKalshiMarketSection(
                game: game,
                kalshi: kalshi,
                prediction: null,
                started: false,
                detail: detail,
                hasDetailLoaded: true,
                onLoadDetail: () => loadedCalled = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Disagrees with books'), findsOneWidget);
      expect(find.text('62%'), findsOneWidget);
      expect(find.text('38%'), findsOneWidget);
      expect(find.text('Yes 63¢'), findsOneWidget);
      expect(find.text('Show price chart & 2 player props'), findsOneWidget);

      await tester.tap(find.text('Show price chart & 2 player props'));
      await tester.pumpAndSettle();

      expect(loadedCalled, isFalse); // already loaded
      expect(find.text('Points'), findsOneWidget);
      expect(find.text('Cooper Flagg'), findsOneWidget);
      expect(find.text('15+ pts 74%'), findsOneWidget);
    });

    testWidgets('CbbKalshiScorecard tallies finished board games',
        (tester) async {
      final game = _sampleGame();
      final kalshi = _sampleKalshiGame(status: 'final');
      const live = CbbLiveScore(
        state: CbbLiveState.finalState,
        status: 'Final',
        home: 80,
        away: 72,
        winner: CbbSide.home,
      );
      final pred = predictGame(game);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CbbKalshiScorecard(
              games: [
                FinishedBoardGame(
                  game: game,
                  prediction: pred,
                  live: live,
                  startsAt: '2026-12-30T20:00:00Z',
                ),
              ],
              kalshiGames: {game.id: kalshi},
            ),
          ),
        ),
      );

      expect(find.textContaining('WHO CALLED THE WINNERS'), findsOneWidget);
      expect(find.text('Kalshi'), findsOneWidget);
      expect(find.text('Sportsbooks'), findsOneWidget);
      expect(find.text('Our model'), findsOneWidget);
      expect(find.text('1/1'), findsNWidgets(2));
    });

    testWidgets('KalshiTennisView renders matches and tournament futures',
        (tester) async {
      final board = KalshiTennisBoard.fromJson({
        'fetched_at': '2026-12-29T10:00:00Z',
        'tours': [
          {
            'key': 'atp',
            'label': 'ATP',
            'matches': [
              {
                'event': 'KXATP-1',
                'url': 'https://kalshi.com/atp1',
                'tournament': 'Brisbane',
                'start': '2026-12-30T04:00:00Z',
                'state': 'upcoming',
                'winner': null,
                'players': [
                  {
                    'name': 'Jannik Sinner',
                    'prob': 0.78,
                    'ask': 0.79,
                    'rank': 1,
                    'points': 11830,
                    'country': 'ITA',
                  },
                  {
                    'name': 'Taylor Fritz',
                    'prob': 0.22,
                    'ask': 0.23,
                    'rank': 4,
                    'points': 5100,
                    'country': 'USA',
                  },
                ],
              },
            ],
          },
        ],
        'futures': [
          {
            'event': 'KXAO-MEN',
            'tour': 'atp',
            'title': 'Australian Open Men\'s Winner',
            'close': '2027-01-31T10:00:00Z',
            'url': 'https://kalshi.com/ao',
            'players': [
              {'name': 'Jannik Sinner', 'prob': 0.35},
              {'name': 'Carlos Alcaraz', 'prob': 0.28},
            ],
          },
        ],
      });

      final provider = CollegeBasketballProvider(
        repository: _FakeKalshiRepository(tennisBoard: board),
      );
      provider.setSport(OddsSport.kalshiTennis);
      await provider.loadKalshiTennis();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: KalshiTennisView(provider: provider),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('ATP · BRISBANE'), findsOneWidget);
      expect(find.text('Jannik Sinner'), findsOneWidget);
      expect(find.text('78%'), findsOneWidget);
      expect(find.text('Yes 79¢'), findsOneWidget);

      await tester.tap(find.text('Tournament winners'));
      await tester.pumpAndSettle();

      expect(find.text('Australian Open Men\'s Winner'), findsOneWidget);
      expect(find.text('Carlos Alcaraz'), findsOneWidget);
      expect(find.text('35%'), findsOneWidget);
    });
  });
}
