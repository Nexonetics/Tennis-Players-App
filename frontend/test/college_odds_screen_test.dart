import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:frontend/models/college_basketball.dart';
import 'package:frontend/providers/college_basketball_provider.dart';
import 'package:frontend/repositories/college_basketball_repository.dart';
import 'package:frontend/screens/college_odds_screen.dart';
import 'package:frontend/services/cbb_live_scores_service.dart';

class _FakeRepository extends CollegeBasketballRepository {
  final CollegeBasketballData payload;
  String? lastRefreshedKey;

  _FakeRepository({
    required this.payload,
  });

  @override
  Future<CollegeBasketballData?> getLatestData({
    bool forceRefresh = false,
  }) async {
    return payload;
  }

  @override
  Future<CollegeBasketballData> refreshOdds(String adminKey) async {
    lastRefreshedKey = adminKey;
    return CollegeBasketballData(
      generatedAt: payload.generatedAt,
      oddsPulledAt: payload.oddsPulledAt,
      sources: payload.sources,
      regions: payload.regions,
      markets: payload.markets,
      men: payload.men,
      women: payload.women,
      oddsApiCredits: const CbbCredits(remaining: 420, used: 80),
    );
  }

  @override
  Future<List<EspnCbbGame>> fetchScoreboard(String slug, String day) async {
    return const [];
  }
}

CollegeBasketballData _buildFixtureData() {
  final teams = [
    const CbbTeam(
      id: '10',
      name: 'Duke Blue Devils',
      shortName: 'Duke',
      location: 'Duke',
      mascot: 'Blue Devils',
      abbreviation: 'DUKE',
      conference: 'ACC',
      wins: 9,
      losses: 1,
      winPct: 0.900,
      record: '9-1',
      homeRecord: '6-0',
      awayRecord: '3-1',
      conferenceRecord: '2-0',
      vsApTop25: '2-1',
      streak: 'W5',
      ppg: 86.0,
      oppPpg: 65.0,
      pointDiff: 21.0,
    ),
    const CbbTeam(
      id: '20',
      name: 'Kansas Jayhawks',
      shortName: 'Kansas',
      location: 'Kansas',
      mascot: 'Jayhawks',
      abbreviation: 'KU',
      conference: 'Big 12',
      wins: 4,
      losses: 6,
      winPct: 0.400,
      record: '4-6',
      homeRecord: '3-2',
      awayRecord: '1-4',
      conferenceRecord: '0-2',
      streak: 'L2',
      ppg: 68.0,
      oppPpg: 74.0,
      pointDiff: -6.0,
    ),
    const CbbTeam(
      id: '30',
      name: 'Gonzaga Bulldogs',
      shortName: 'Gonzaga',
      location: 'Gonzaga',
      mascot: 'Bulldogs',
      abbreviation: 'GONZ',
      conference: 'WCC',
      wins: 8,
      losses: 2,
      winPct: 0.800,
      record: '8-2',
      homeRecord: '5-0',
      awayRecord: '3-2',
      conferenceRecord: '1-0',
      streak: 'W3',
      ppg: 84.5,
      oppPpg: 69.0,
      pointDiff: 15.5,
    ),
    const CbbTeam(
      id: '40',
      name: 'Arizona Wildcats',
      shortName: 'Arizona',
      location: 'Arizona',
      mascot: 'Wildcats',
      abbreviation: 'ARIZ',
      conference: 'Big 12',
      wins: 4,
      losses: 5,
      winPct: 0.444,
      record: '4-5',
      homeRecord: '3-1',
      awayRecord: '1-4',
      conferenceRecord: '1-1',
      streak: 'L1',
      ppg: 74.0,
      oppPpg: 75.5,
      pointDiff: -1.5,
    ),
  ];

  // Game 1: Upcoming game with strong value lean (Duke underdog vs Kansas or Duke fair-value)
  final g1 = CbbGame(
    id: 'game-1',
    commenceTime: '2026-12-02T18:00:00Z',
    home: const CbbGameSide(
      name: 'Duke Blue Devils',
      shortName: 'Duke',
      teamId: '10',
      conference: 'ACC',
      record: '9-1',
      venueRecord: '6-0',
      conferenceRecord: '2-0',
      streak: 'W5',
      ppg: 86.0,
      oppPpg: 65.0,
    ),
    away: const CbbGameSide(
      name: 'Kansas Jayhawks',
      shortName: 'Kansas',
      teamId: '20',
      conference: 'Big 12',
      record: '4-6',
      venueRecord: '1-4',
      conferenceRecord: '0-2',
      streak: 'L2',
      ppg: 68.0,
      oppPpg: 74.0,
    ),
    bestMoneyline: const CbbBestMoneyline(
      home: CbbPriceQuote(price: -120, book: 'DraftKings'),
      away: CbbPriceQuote(price: 105, book: 'FanDuel'),
    ),
    fairWinProb: const CbbSideDoubles(home: 0.54, away: 0.46),
    consensusSpread: const CbbSideDoubles(home: -1.5, away: 1.5),
    consensusTotal: 142.5,
    books: const [
      CbbBookLine(
        key: 'draftkings',
        title: 'DraftKings',
        moneyline: CbbMoneylineLine(home: -120, away: 100),
        spread: CbbSpreadLine(
          home: CbbPrice(point: -1.5, price: -110),
          away: CbbPrice(point: 1.5, price: -110),
        ),
        total: CbbTotalLine(
          over: CbbPrice(point: 142.5, price: -110),
          under: CbbPrice(point: 142.5, price: -110),
        ),
      ),
      CbbBookLine(
        key: 'fanduel',
        title: 'FanDuel',
        moneyline: CbbMoneylineLine(home: -130, away: 105),
        spread: CbbSpreadLine(
          home: CbbPrice(point: -1.5, price: -112),
          away: CbbPrice(point: 1.5, price: -108),
        ),
        total: CbbTotalLine(
          over: CbbPrice(point: 142.5, price: -105),
          under: CbbPrice(point: 142.5, price: -115),
        ),
      ),
    ],
  );

  // Game 2: Record-vs-odds mismatch & upset watch (Gonzaga 8-2 is underdog vs Arizona 4-5)
  final g2 = CbbGame(
    id: 'game-2',
    commenceTime: '2026-12-02T20:00:00Z',
    home: const CbbGameSide(
      name: 'Gonzaga Bulldogs',
      shortName: 'Gonzaga',
      teamId: '30',
      conference: 'WCC',
      record: '8-2',
      venueRecord: '5-0',
      conferenceRecord: '1-0',
      streak: 'W3',
      ppg: 84.5,
      oppPpg: 69.0,
    ),
    away: const CbbGameSide(
      name: 'Arizona Wildcats',
      shortName: 'Arizona',
      teamId: '40',
      conference: 'Big 12',
      record: '4-5',
      venueRecord: '1-4',
      conferenceRecord: '1-1',
      streak: 'L1',
      ppg: 74.0,
      oppPpg: 75.5,
    ),
    bestMoneyline: const CbbBestMoneyline(
      home: CbbPriceQuote(price: 135, book: 'BetMGM'),
      away: CbbPriceQuote(price: -155, book: 'DraftKings'),
    ),
    fairWinProb: const CbbSideDoubles(home: 0.41, away: 0.59),
    consensusSpread: const CbbSideDoubles(home: 3.5, away: -3.5),
    consensusTotal: 156.5,
    books: const [
      CbbBookLine(
        key: 'betmgm',
        title: 'BetMGM',
        moneyline: CbbMoneylineLine(home: 135, away: -160),
      ),
    ],
  );

  return CollegeBasketballData(
    generatedAt: '2026-12-02T11:00:00Z',
    oddsPulledAt: '2026-12-02T11:00:00Z',
    sources: const CbbSources(odds: 'The Odds API', records: 'ESPN'),
    regions: 'us',
    markets: const ['h2h', 'spreads', 'totals'],
    men: CbbLeague(
      title: "NCAA Men's Basketball",
      season: '2026-27',
      oddsSportKey: 'basketball_ncaab',
      recordsUpdatedAt: '2026-12-02T11:00:00Z',
      oddsUpdatedAt: '2026-12-02T11:00:00Z',
      oddsStatus: CbbOddsStatus.ok,
      games: [g1, g2],
      unmatchedTeams: const [],
      teams: teams,
    ),
    women: CbbLeague(
      title: "NCAA Women's Basketball",
      season: '2026-27',
      oddsSportKey: 'basketball_wncaab',
      recordsUpdatedAt: '2026-12-02T11:00:00Z',
      oddsUpdatedAt: '2026-12-02T11:00:00Z',
      oddsStatus: CbbOddsStatus.inactive,
      games: const [],
      unmatchedTeams: const [],
      teams: [teams.first],
    ),
  );
}

Widget _wrapWithApp(CollegeBasketballProvider provider, {Key? screenKey}) {
  return ChangeNotifierProvider<CollegeBasketballProvider>.value(
    value: provider,
    child: MaterialApp(
      home: Scaffold(
        backgroundColor: const Color(0xFFE0EAFC),
        body: CollegeOddsScreen(key: screenKey, isActive: true),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'CollegeOddsScreen displays leans, games, expandable panels, filters, standings, and admin refresh',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _FakeRepository(payload: _buildFixtureData());
      final provider = CollegeBasketballProvider(
        repository: repo,
        nowProvider: () => DateTime.utc(2026, 12, 2, 12, 0),
      );

      await tester.pumpWidget(_wrapWithApp(provider));
      await tester.pumpAndSettle();

      // Top leans render
      expect(find.text("Today's betting leans"), findsOneWidget);

      // Scroll to first game (Duke vs Kansas)
      await tester.scrollUntilVisible(
        find.text('Duke'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Duke'), findsWidgets);
      expect(find.text('Kansas'), findsWidgets);

      // Scroll to second game (Gonzaga vs Arizona)
      await tester.scrollUntilVisible(
        find.text('Gonzaga'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Gonzaga'), findsWidgets);
      expect(find.text('Arizona'), findsWidgets);
      expect(
        find.textContaining('Mismatch: Gonzaga has the better record'),
        findsOneWidget,
      );

      // Filter to Upset watch
      await tester.scrollUntilVisible(
        find.textContaining('Upset watch'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.textContaining('Upset watch'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Upset watch'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Gonzaga'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Gonzaga'), findsWidgets);
      expect(find.text('Duke'), findsNothing);

      // Reset filter to All games
      await tester.scrollUntilVisible(
        find.textContaining('All games'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.textContaining('All games'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('All games'));
      await tester.pumpAndSettle();

      // Expand prediction, win-loss analysis, and sportsbooks on first card
      await tester.scrollUntilVisible(
        find.text('Show more').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Show more').first);
      await tester.pumpAndSettle();
      expect(find.text('PREDICTION'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Show win–loss analysis').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Show win–loss analysis').first);
      await tester.pumpAndSettle();
      expect(find.text('Season record'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Compare 2 sportsbooks').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Compare 2 sportsbooks').first);
      await tester.pumpAndSettle();
      expect(find.text('SPORTSBOOK'), findsOneWidget);
      expect(find.text('DraftKings'), findsWidgets);

      // Scroll back to top controls before switching gender/tab
      await tester.scrollUntilVisible(
        find.text('Women'),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Women'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "No NCAA Women's Basketball betting lines are posted right now.",
        ),
        findsOneWidget,
      );

      // Switch back to Men and open Team Records
      await tester.scrollUntilVisible(
        find.text('Team Records'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Men'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Team Records'));
      await tester.pumpAndSettle();

      expect(find.text('Duke Blue Devils'), findsOneWidget);
      expect(find.text('Kansas Jayhawks'), findsOneWidget);

      // Search team
      await tester.enterText(
        find.byType(TextField),
        'Gonzaga',
      );
      await tester.pumpAndSettle();
      expect(find.text('Gonzaga Bulldogs'), findsOneWidget);
      expect(find.text('Duke Blue Devils'), findsNothing);

      // Admin refresh flow
      await tester.tap(find.text('Fetch latest odds'));
      await tester.pumpAndSettle();
      expect(find.text('Admin Password'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'my-secret',
      );
      await tester.tap(find.text('Fetch odds'));
      await tester.pumpAndSettle();

      expect(repo.lastRefreshedKey, 'my-secret');
      expect(
        find.text('Odds updated · 420 credits left this month'),
        findsOneWidget,
      );

      // Clean up active polling timer before ending test
      provider.setScreenActive(false);
    },
  );

  testWidgets(
      'CollegeOddsScreen renders cleanly on 768px tablet and 1200px desktop viewports',
      (tester) async {
    for (final size in const [Size(768, 900), Size(1200, 900)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      final repo = _FakeRepository(payload: _buildFixtureData());
      final provider = CollegeBasketballProvider(
        repository: repo,
        nowProvider: () => DateTime.utc(2026, 12, 2, 12, 0),
      );

      await tester.pumpWidget(
        _wrapWithApp(provider, screenKey: ValueKey(size)),
      );
      await tester.pumpAndSettle();

      expect(find.text("Today's betting leans"), findsOneWidget);
      expect(find.text('Duke'), findsWidgets);
      provider.setScreenActive(false);
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
