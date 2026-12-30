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
  final Future<List<EspnCbbGame>> Function(String slug, String day)?
      scoreboardHandler;
  String? lastRefreshedKey;
  final List<String> fetchedScoreboardKeys = [];

  _FakeRepository({
    required this.payload,
    this.scoreboardHandler,
  });

  @override
  Future<CollegeBasketballData?> getLatestData({
    OddsSport sport = OddsSport.collegeBasketball,
    bool forceRefresh = false,
  }) async {
    return payload;
  }

  @override
  Future<CollegeBasketballData> refreshOdds(
    String adminKey, {
    OddsSport sport = OddsSport.collegeBasketball,
  }) async {
    lastRefreshedKey = adminKey;
    return CollegeBasketballData(
      generatedAt: payload.generatedAt,
      oddsPulledAt: payload.oddsPulledAt,
      sources: payload.sources,
      regions: payload.regions,
      markets: payload.markets,
      men: payload.men,
      women: payload.women,
      nba: payload.nba,
      nfl: payload.nfl,
      atp: payload.atp,
      wta: payload.wta,
      oddsApiCredits: const CbbCredits(remaining: 420, used: 80),
    );
  }

  @override
  Future<List<EspnCbbGame>> fetchScoreboard(String slug, String day) async {
    fetchedScoreboardKeys.add('$slug:$day');
    if (scoreboardHandler != null) {
      return scoreboardHandler!(slug, day);
    }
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
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Women'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          "No NCAA Women's Basketball betting lines are posted right now.",
        ),
        findsOneWidget,
      );

      // Switch back to Men and open Team Records
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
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

  testWidgets(
    'Finished tab moves completed games, mutes pre-game lines, filters search, paginates days, and preserves filters',
    (tester) async {
      tester.view.physicalSize = const Size(820, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = _FakeRepository(
        payload: _buildFixtureData(),
        scoreboardHandler: (slug, day) async {
          if (slug == 'basketball/mens-college-basketball' && day == '20261202') {
            return const [
              EspnCbbGame(
                id: 'espn-g1',
                homeId: '10',
                awayId: '20',
                homeTeam: EspnCbbTeam(
                  name: 'Duke Blue Devils',
                  shortName: 'Duke',
                  record: '10-1',
                ),
                awayTeam: EspnCbbTeam(
                  name: 'Kansas Jayhawks',
                  shortName: 'Kansas',
                  record: '4-7',
                ),
                startsAt: '2026-12-02T18:00:00Z',
                isPre: false,
                state: CbbLiveState.finalState,
                status: 'Final',
                home: 78,
                away: 69,
                winner: CbbSide.home,
              ),
              EspnCbbGame(
                id: 'espn-other-1',
                homeId: '153',
                awayId: '96',
                homeTeam: EspnCbbTeam(
                  name: 'North Carolina Tar Heels',
                  shortName: 'UNC',
                  record: '8-1',
                ),
                awayTeam: EspnCbbTeam(
                  name: 'Kentucky Wildcats',
                  shortName: 'Kentucky',
                  record: '6-3',
                ),
                startsAt: '2026-12-02T17:00:00Z',
                isPre: false,
                state: CbbLiveState.finalState,
                status: 'Final',
                home: 74,
                away: 71,
                winner: CbbSide.home,
              ),
            ];
          }
          if (slug == 'basketball/mens-college-basketball' && day == '20261130') {
            return const [
              EspnCbbGame(
                id: 'espn-nov30',
                homeId: '2250',
                awayId: '239',
                homeTeam: EspnCbbTeam(
                  name: 'UConn Huskies',
                  shortName: 'UConn',
                  record: '7-1',
                ),
                awayTeam: EspnCbbTeam(
                  name: 'Baylor Bears',
                  shortName: 'Baylor',
                  record: '5-3',
                ),
                startsAt: '2026-12-01T00:00:00Z',
                isPre: false,
                state: CbbLiveState.finalState,
                status: 'Final',
                home: 81,
                away: 70,
                winner: CbbSide.home,
              ),
            ];
          }
          return const [];
        },
      );

      final provider = CollegeBasketballProvider(
        repository: repo,
        // g1 tipped off 30 min ago (in live poll window); g2 tips off in 1.5h
        nowProvider: () => DateTime.utc(2026, 12, 2, 18, 30),
      );

      await tester.pumpWidget(_wrapWithApp(provider));
      await tester.pumpAndSettle();

      // g1 (Duke vs Kansas) was marked Final by ESPN -> moved off Upcoming/Live
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Finished'), findsOneWidget);
      expect(
        find.text('1 finished game moved to the Finished tab →'),
        findsOneWidget,
      );
      expect(find.text('Gonzaga'), findsWidgets);
      expect(find.text('Duke'), findsNothing);

      // Select Upset watch filter, jump to Finished, and ensure filter is preserved on return
      await tester.ensureVisible(find.textContaining('Upset watch'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Upset watch'));
      await tester.pumpAndSettle();
      expect(provider.filter, CbbGameFilter.upsets);

      await tester.tap(find.text('1 finished game moved to the Finished tab →'));
      await tester.pumpAndSettle();

      expect(provider.gamesSubTab, CbbGamesSubTab.finished);
      expect(find.text('ON THE ODDS BOARD'), findsOneWidget);
      expect(find.text('OTHER DIVISION I RESULTS'), findsOneWidget);
      expect(find.text('Duke'), findsWidgets);
      expect(find.text('78'), findsOneWidget);
      expect(find.text('UNC'), findsOneWidget);
      expect(find.text('Kentucky'), findsOneWidget);
      expect(find.text('2 finished'), findsOneWidget);

      // Expand sportsbooks on finished board card -> shows muted pre-game notice
      await tester.scrollUntilVisible(
        find.text('Compare 2 sportsbooks'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Compare 2 sportsbooks'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Pre-game prices. The game has started, so these lines can no longer be bet.',
        ),
        findsOneWidget,
      );

      // Filter Finished games by team search
      await tester.scrollUntilVisible(
        find.byType(TextField),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byType(TextField), 'UNC');
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 finished'), findsOneWidget);
      expect(find.text('Duke'), findsNothing);

      // Clear team search
      await tester.tap(find.byTooltip('Clear team search'));
      await tester.pumpAndSettle();
      expect(find.text('2 finished'), findsOneWidget);

      // Load 3rd historical day ("Show results from Mon, Nov 30")
      await tester.scrollUntilVisible(
        find.text('Show results from Mon, Nov 30'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Show results from Mon, Nov 30'));
      await tester.pumpAndSettle();
      expect(find.text('Mon, Nov 30'), findsOneWidget);
      expect(find.text('UConn'), findsOneWidget);

      // Switch back to Upcoming -> Upset watch filter remained intact
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upcoming'));
      await tester.pumpAndSettle();
      expect(provider.filter, CbbGameFilter.upsets);
      expect(find.text('Gonzaga'), findsWidgets);

      // Switch to Women (inactive odds) -> "See finished games →" switches to Finished tab
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Women'));
      await tester.pumpAndSettle();
      expect(find.text('See finished games →'), findsOneWidget);
      await tester.tap(find.text('See finished games →'));
      await tester.pumpAndSettle();
      expect(provider.gamesSubTab, CbbGamesSubTab.finished);
      expect(
        find.text('No completed Division I games recorded on this date.'),
        findsWidgets,
      );

      provider.setScreenActive(false);
    },
  );

  test('pollFinishedGames preserves loaded results on background error and recovers on retry', () async {
    var shouldThrow = true;
    final repo = _FakeRepository(
      payload: _buildFixtureData(),
      scoreboardHandler: (slug, day) async {
        if (shouldThrow) {
          throw Exception('temporary failure');
        }
        if (day == '20261202') {
          return const [
            EspnCbbGame(
              id: 'e-live',
              homeId: '10',
              awayId: '20',
              homeTeam: EspnCbbTeam(name: 'Duke', shortName: 'Duke'),
              awayTeam: EspnCbbTeam(name: 'Kansas', shortName: 'Kansas'),
              startsAt: '2026-12-02T18:00:00Z',
              isPre: false,
              state: CbbLiveState.finalState,
              status: 'Final',
              home: 80,
              away: 72,
              winner: CbbSide.home,
            ),
          ];
        }
        return const [];
      },
    );

    final provider = CollegeBasketballProvider(
      repository: repo,
      nowProvider: () => DateTime.utc(2026, 12, 2, 18, 30),
    );
    await provider.loadInitialData();

    provider.setGamesSubTab(CbbGamesSubTab.finished);
    await pumpEventQueue();
    expect(provider.finishedSections.first.status, FinishedDayStatus.error);

    shouldThrow = false;
    await provider.retryFinishedGames();
    expect(provider.finishedSections.first.status, FinishedDayStatus.ok);
    expect(provider.finishedSections.first.totalCount, 1);

    // Subsequent poll error keeps previously loaded day data intact
    shouldThrow = true;
    await provider.pollFinishedGames(onlyDueOrMissing: true);
    expect(provider.finishedSections.first.status, FinishedDayStatus.ok);
    expect(provider.finishedSections.first.totalCount, 1);
  });

  testWidgets('CollegeOddsScreen meets Flutter accessibility guidelines on Upcoming and Finished tabs',
      (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _FakeRepository(
      payload: _buildFixtureData(),
      scoreboardHandler: (slug, day) async => const [
        EspnCbbGame(
          id: 'espn-a11y',
          homeId: '153',
          awayId: '96',
          homeTeam: EspnCbbTeam(name: 'UNC', shortName: 'UNC', record: '8-1'),
          awayTeam:
              EspnCbbTeam(name: 'Kentucky', shortName: 'Kentucky', record: '6-3'),
          startsAt: '2026-12-02T17:00:00Z',
          isPre: false,
          state: CbbLiveState.finalState,
          status: 'Final',
          home: 74,
          away: 71,
          winner: CbbSide.home,
        ),
      ],
    );
    final provider = CollegeBasketballProvider(
      repository: repo,
      nowProvider: () => DateTime.utc(2026, 12, 2, 12, 0),
    );

    await tester.pumpWidget(_wrapWithApp(provider));
    await tester.pumpAndSettle();

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    await tester.tap(find.text('Finished'));
    await tester.pumpAndSettle();

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));

    provider.setScreenActive(false);
    handle.dispose();
  });

  testWidgets(
      'Shows all-finished summary when every board game finishes, excludes finished leans, and preserves sort across tabs',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repo = _FakeRepository(
      payload: _buildFixtureData(),
      scoreboardHandler: (slug, day) async {
        if (slug == 'basketball/mens-college-basketball' && day == '20261202') {
          return const [
            EspnCbbGame(
              id: 'espn-g1',
              homeId: '10',
              awayId: '20',
              homeTeam: EspnCbbTeam(name: 'Duke', shortName: 'Duke'),
              awayTeam: EspnCbbTeam(name: 'Kansas', shortName: 'Kansas'),
              startsAt: '2026-12-02T18:00:00Z',
              isPre: false,
              state: CbbLiveState.finalState,
              status: 'Final',
              home: 80,
              away: 70,
              winner: CbbSide.home,
            ),
            EspnCbbGame(
              id: 'espn-g2',
              homeId: '30',
              awayId: '40',
              homeTeam: EspnCbbTeam(name: 'Gonzaga', shortName: 'Gonzaga'),
              awayTeam: EspnCbbTeam(name: 'Arizona', shortName: 'Arizona'),
              startsAt: '2026-12-02T20:00:00Z',
              isPre: false,
              state: CbbLiveState.finalState,
              status: 'Final',
              home: 79,
              away: 72,
              winner: CbbSide.home,
            ),
          ];
        }
        return const [];
      },
    );

    final provider = CollegeBasketballProvider(
      repository: repo,
      nowProvider: () => DateTime.utc(2026, 12, 2, 21, 30),
    );
    provider.setSort(CbbGameSort.confidence);

    await tester.pumpWidget(_wrapWithApp(provider));
    await tester.pumpAndSettle();

    expect(provider.upcomingGames, isEmpty);
    expect(provider.finishedBoardCount, 2);
    expect(provider.topLeans, isEmpty);
    expect(find.text('All 2 games have finished.'), findsOneWidget);
    expect(
      find.text('Full scores and records are on the Finished tab.'),
      findsOneWidget,
    );

    await tester.tap(find.text('See finished games →'));
    await tester.pumpAndSettle();

    expect(provider.gamesSubTab, CbbGamesSubTab.finished);
    expect(provider.sort, CbbGameSort.confidence);
    expect(find.byTooltip('Pre-game total'), findsWidgets);

    provider.setGamesSubTab(CbbGamesSubTab.upcoming);
    await tester.pumpAndSettle();
    expect(provider.sort, CbbGameSort.confidence);

    provider.setScreenActive(false);
  });

  testWidgets('Supports NBA, NFL, Tennis sport switching and Upsets/Mismatch tabs',
      (tester) async {
    final base = _buildFixtureData();
    final multiSportPayload = CollegeBasketballData(
      generatedAt: base.generatedAt,
      oddsPulledAt: base.oddsPulledAt,
      sources: base.sources,
      regions: base.regions,
      markets: base.markets,
      men: base.men,
      women: base.women,
      nba: const CbbLeague(
        title: 'NBA',
        season: '2026-27',
        oddsSportKey: 'basketball_nba',
        recordsUpdatedAt: '2026-12-02T12:00:00Z',
        oddsUpdatedAt: '2026-12-02T12:00:00Z',
        oddsStatus: CbbOddsStatus.ok,
        games: [
          CbbGame(
            id: 'nba-1',
            commenceTime: '2026-12-02T22:00:00Z',
            home: CbbGameSide(
              name: 'Boston Celtics',
              shortName: 'Celtics',
              teamId: 'bos',
              record: '15-3',
            ),
            away: CbbGameSide(
              name: 'Miami Heat',
              shortName: 'Heat',
              teamId: 'mia',
              record: '8-10',
            ),
            bestMoneyline: CbbBestMoneyline(
              home: CbbPriceQuote(price: 120, book: 'BookA'),
              away: CbbPriceQuote(price: -140, book: 'BookA'),
            ),
            fairWinProb: CbbSideDoubles(home: 0.44, away: 0.56),
            books: [],
          ),
        ],
        unmatchedTeams: [],
        teams: [
          CbbTeam(
            id: 'bos',
            name: 'Boston Celtics',
            shortName: 'Celtics',
            location: 'Boston',
            mascot: 'Celtics',
            abbreviation: 'BOS',
            conference: 'East',
            wins: 15,
            losses: 3,
            record: '15-3',
          ),
        ],
      ),
      atp: const CbbLeague(
        title: 'ATP Singles',
        season: '2026',
        oddsSportKey: 'tennis_atp',
        recordsUpdatedAt: '2026-12-02T12:00:00Z',
        oddsUpdatedAt: '2026-12-02T12:00:00Z',
        oddsStatus: CbbOddsStatus.ok,
        games: [
          CbbGame(
            id: 'atp-1',
            commenceTime: '2026-12-02T22:00:00Z',
            home: CbbGameSide(
              name: 'Carlos Alcaraz',
              shortName: 'Alcaraz',
              teamId: '1',
              rank: 2,
              points: 8000,
              conference: 'ESP',
            ),
            away: CbbGameSide(
              name: 'Jannik Sinner',
              shortName: 'Sinner',
              teamId: '2',
              rank: 1,
              points: 9500,
              conference: 'ITA',
            ),
            bestMoneyline: CbbBestMoneyline(
              home: CbbPriceQuote(price: 110, book: 'BookA'),
              away: CbbPriceQuote(price: -130, book: 'BookA'),
            ),
            fairWinProb: CbbSideDoubles(home: 0.46, away: 0.54),
            books: [],
          ),
        ],
        unmatchedTeams: [],
        teams: [
          CbbTeam(
            id: '2',
            name: 'Jannik Sinner',
            shortName: 'Sinner',
            location: '',
            mascot: '',
            abbreviation: 'ITA',
            conference: 'ITA',
            wins: 0,
            losses: 0,
            rank: 1,
            points: 9500,
          ),
        ],
      ),
    );

    final repo = _FakeRepository(payload: multiSportPayload);
    final provider = CollegeBasketballProvider(
      repository: repo,
      nowProvider: () => DateTime.utc(2026, 12, 2, 18, 0),
    );

    await tester.pumpWidget(_wrapWithApp(provider));
    await tester.pumpAndSettle();

    // Switch to NBA
    await tester.tap(find.text('NBA'));
    await tester.pumpAndSettle();
    expect(provider.sport, OddsSport.nba);
    expect(find.text('Celtics'), findsWidgets);
    // Gender toggle hidden for NBA
    expect(find.text('Men'), findsNothing);

    // Check Mismatch sub-tab on NBA (Celtics 15-3 is +120 underdog vs Heat 8-10)
    await tester.tap(find.text('Mismatch'));
    await tester.pumpAndSettle();
    expect(provider.gamesSubTab, CbbGamesSubTab.mismatch);
    expect(find.text('MISMATCH'), findsWidgets);

    // Check Upsets sub-tab
    await tester.tap(find.text('Upsets'));
    await tester.pumpAndSettle();
    expect(provider.gamesSubTab, CbbGamesSubTab.upsets);
    expect(
      find.text('No upsets right now. Every favorite is leading or won.'),
      findsOneWidget,
    );

    // Switch to Tennis
    await tester.tap(find.text('Tennis'));
    await tester.pumpAndSettle();
    expect(provider.sport, OddsSport.tennis);
    expect(find.text('ATP'), findsOneWidget);
    expect(find.text('WTA'), findsOneWidget);
    expect(find.text('Rankings'), findsOneWidget);

    await tester.tap(find.text('Rankings'));
    await tester.pumpAndSettle();
    expect(find.text('Jannik Sinner'), findsOneWidget);
    expect(find.text('9500'), findsOneWidget);

    provider.setScreenActive(false);
  });
}
