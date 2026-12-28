import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:frontend/firebase_options.dart';
import 'package:provider/provider.dart';
import 'providers/player_provider.dart';
import 'providers/tt_player_provider.dart';
import 'providers/football_national_team_provider.dart';
import 'providers/basketball_national_team_provider.dart';
import 'providers/college_basketball_provider.dart';
import 'providers/sport_provider.dart';
import 'screens/search_screen.dart';
import 'screens/top_players_screen.dart';
import 'screens/tt_search_screen.dart';
import 'screens/tt_top_players_screen.dart';
import 'screens/football_team_search_screen.dart';
import 'screens/football_top_teams_screen.dart';
import 'screens/basketball_team_search_screen.dart';
import 'screens/basketball_top_teams_screen.dart';
import 'screens/college_odds_screen.dart';
import 'screens/player_compare_screen.dart';
import 'screens/tt_player_compare_screen.dart';
import 'screens/football_team_compare_screen.dart';
import 'screens/basketball_team_compare_screen.dart';
import 'services/notification_service.dart';
import 'widgets/glass_widgets.dart';
import 'widgets/notification_permission_sheet.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  NotificationService.instance.initialize();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => PlayerProvider()),
        ChangeNotifierProvider(create: (_) => TtPlayerProvider()),
        ChangeNotifierProvider(create: (_) => FootballNationalTeamProvider()),
        ChangeNotifierProvider(create: (_) => BasketballNationalTeamProvider()),
        ChangeNotifierProvider(create: (_) => CollegeBasketballProvider()),
        ChangeNotifierProvider(create: (_) => SportProvider()),
      ],
      child: const TennisApp(),
    ),
  );
}

class TennisApp extends StatelessWidget {
  const TennisApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SportsSearch',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFA2E72),
          primary: const Color(0xFFFA2E72),
          surface: const Color(0xFFF8FAFC),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF8FAFC),
        dividerColor: const Color(0xFFF1F5F9),
        appBarTheme: const AppBarTheme(
          toolbarHeight: 48,
          centerTitle: true,
          backgroundColor: Color(0xFFF8FAFC),
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          elevation: 0,
          titleTextStyle: TextStyle(
            color: Color(0xFF0F172A),
            fontSize: 17,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
      ),
      home: const MainNavigation(),
    );
  }
}

// ── Breakpoints ──────────────────────────────────────────────────────────────
const double _kCompactBreakpoint = 600; // below = mobile bottom nav

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  static const Color _kBrandPink = Color(0xFFFA2E72);
  static const Color _kBrandPinkLight = Color(0xFFFDF2F4);
  static const Color _kBrandPinkDark = Color(0xFFE02263);
  int _selectedIndex = 0; // 0: Rankings, 1: Search, 2: Compare, 3: College Odds

  @override
  void initState() {
    super.initState();
    NotificationService.instance.setOnNotificationTap(_handleNotificationTap);
    _maybeShowNotificationPrimer();
  }

  Future<void> _maybeShowNotificationPrimer() async {
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    final shouldShow =
        await NotificationService.instance.shouldShowPrePermissionPrompt();
    if (shouldShow && mounted) {
      await showNotificationPrimerSheet(context);
    }
  }

  void _handleNotificationTap(Map<String, dynamic> data) {
    if (!mounted) return;
    final type = data['type']?.toString();
    final sportKey = data['sport']?.toString();

    if (sportKey != null) {
      final sportType = switch (sportKey) {
        'tennis' => SportType.tennis,
        'table_tennis' => SportType.tableTennis,
        'football' => SportType.football,
        'basketball' => SportType.basketball,
        _ => null,
      };
      if (sportType != null) {
        final sport = SportProvider.allSports.firstWhere(
          (s) => s.type == sportType,
        );
        Provider.of<SportProvider>(context, listen: false).setSport(sport);
      }
    }

    setState(() {
      if (type == 'odds_update') {
        _selectedIndex = 3;
      } else {
        _selectedIndex = 0;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final sportProvider = Provider.of<SportProvider>(context);
    final currentSport = sportProvider.currentSport;
    final isCollegeOdds = _selectedIndex == 3;
    const activeAccent = _kBrandPink;

    final List<Widget> screens = [
      _getRankingsScreen(currentSport.type),
      _getSearchScreen(currentSport.type),
      _getCompareScreen(currentSport.type),
      CollegeOddsScreen(isActive: isCollegeOdds),
    ];

    final List<_NavDef> navItems = [
      const _NavDef(
        Icons.leaderboard_outlined,
        Icons.leaderboard_rounded,
        'Rankings',
        _kBrandPink,
      ),
      const _NavDef(
        Icons.search_rounded,
        Icons.search_rounded,
        'Search',
        _kBrandPink,
      ),
      const _NavDef(
        Icons.compare_arrows_rounded,
        Icons.compare_arrows_rounded,
        'Compare',
        _kBrandPink,
      ),
      const _NavDef(
        Icons.paid_outlined,
        Icons.paid_rounded,
        'Odds',
        _kBrandPinkDark,
      ),
    ];

    // Safety check: if index is out of bounds
    final displayIndex = _selectedIndex >= screens.length ? 0 : _selectedIndex;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= _kCompactBreakpoint;
        return isWide
            ? _wideLayout(
                context,
                screens,
                navItems,
                currentSport,
                sportProvider,
                displayIndex,
                activeAccent,
                isCollegeOdds,
              )
            : _compactLayout(
                context,
                screens,
                navItems,
                currentSport,
                sportProvider,
                displayIndex,
                activeAccent,
                isCollegeOdds,
              );
      },
    );
  }

  void _clearAllSearchProviders() {
    Provider.of<PlayerProvider>(context, listen: false).clearSearch();
    Provider.of<TtPlayerProvider>(context, listen: false).clearSearch();
    Provider.of<FootballNationalTeamProvider>(context, listen: false)
        .clearSearch();
    Provider.of<BasketballNationalTeamProvider>(context, listen: false)
        .clearSearch();
  }

  Widget _getSearchScreen(SportType type) {
    switch (type) {
      case SportType.tennis:
        return const SearchScreen();
      case SportType.tableTennis:
        return const TtSearchScreen();
      case SportType.football:
        return const FootballTeamSearchScreen();
      case SportType.basketball:
        return const BasketballTeamSearchScreen();
    }
  }

  Widget _getRankingsScreen(SportType type) {
    switch (type) {
      case SportType.tennis:
        return const TopPlayersScreen();
      case SportType.tableTennis:
        return const TtTopPlayersScreen();
      case SportType.football:
        return const FootballTopTeamsScreen();
      case SportType.basketball:
        return const BasketballTopTeamsScreen();
    }
  }

  Widget _getCompareScreen(SportType type) {
    switch (type) {
      case SportType.tennis:
        return const PlayerCompareScreen();
      case SportType.tableTennis:
        return const TtPlayerCompareScreen();
      case SportType.football:
        return const FootballTeamCompareScreen();
      case SportType.basketball:
        return const BasketballTeamCompareScreen();
    }
  }

  // ── Wide layout (web / tablet) ─────────────────────────────────────────────
  Widget _wideLayout(
    BuildContext context,
    List<Widget> screens,
    List<_NavDef> navItems,
    Sport currentSport,
    SportProvider sportProvider,
    int displayIndex,
    Color activeAccent,
    bool isCollegeOdds,
  ) {
    final sideSport = Sport(
      type: currentSport.type,
      name: currentSport.name,
      icon: currentSport.icon,
      accentColor: activeAccent,
    );
    return LiquidBackground(
      child: Scaffold(
        appBar: _buildAppBar(context, currentSport, isCollegeOdds),
        body: Row(
          children: [
            _SideRail(
              selectedIndex: displayIndex,
              navItems: navItems,
              onTap: (i) {
                if (_selectedIndex != i) {
                  _clearAllSearchProviders();
                  setState(() => _selectedIndex = i);
                }
              },
              currentSport: sideSport,
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: isCollegeOdds ? 1040 : 720,
                  ),
                  child: Column(
                    children: [
                      if (!isCollegeOdds)
                        _SportCategoryBar(
                          sportProvider: sportProvider,
                          currentSport: currentSport,
                        ),
                      Expanded(
                        child: IndexedStack(
                          index: displayIndex,
                          children: screens,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Compact layout (mobile) ────────────────────────────────────────────────
  Widget _compactLayout(
    BuildContext context,
    List<Widget> screens,
    List<_NavDef> navItems,
    Sport currentSport,
    SportProvider sportProvider,
    int displayIndex,
    Color activeAccent,
    bool isCollegeOdds,
  ) {
    return LiquidBackground(
      child: Scaffold(
        extendBody: true,
        appBar: _buildAppBar(context, currentSport, isCollegeOdds),
        body: Column(
          children: [
            if (!isCollegeOdds)
              _SportCategoryBar(
                sportProvider: sportProvider,
                currentSport: currentSport,
              ),
            Expanded(
              child: IndexedStack(
                index: displayIndex,
                children: screens,
              ),
            ),
          ],
        ),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Container(
            height: 54,
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.12),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.max,
              children: List.generate(
                navItems.length,
                (i) => Expanded(
                  child: _BottomNavItem(
                    def: navItems[i],
                    accentColor: activeAccent,
                    activeBg: _kBrandPinkLight,
                    isSelected: displayIndex == i,
                    onTap: () {
                      if (_selectedIndex != i) {
                        _clearAllSearchProviders();
                        setState(() => _selectedIndex = i);
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    Sport currentSport,
    bool isCollegeOdds,
  ) {
    final oddsTitle = isCollegeOdds
        ? context.watch<CollegeBasketballProvider>().sport.title
        : currentSport.name;
    return AppBar(
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isCollegeOdds ? Icons.paid_rounded : currentSport.icon,
            color: _kBrandPink,
            size: 22,
          ),
          const SizedBox(width: 8),
          Text(oddsTitle),
        ],
      ),
      actions: [
        if (NotificationService.instance.isSupportedPlatform)
          ValueListenableBuilder<AuthorizationStatus>(
            valueListenable: NotificationService.instance.permissionStatus,
            builder: (context, status, _) {
              final isEnabled = status == AuthorizationStatus.authorized ||
                  status == AuthorizationStatus.provisional;
              return IconButton(
                tooltip: 'Notification Preferences',
                icon: Icon(
                  isEnabled
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  color: isEnabled ? _kBrandPink : const Color(0xFF64748B),
                ),
                onPressed: () => showNotificationPreferencesSheet(context),
              );
            },
          ),
      ],
    );
  }
}

// ── Sport Category Bar ───────────────────────────────────────────────────────
class _SportCategoryBar extends StatelessWidget {
  final SportProvider sportProvider;
  final Sport currentSport;

  const _SportCategoryBar({
    required this.sportProvider,
    required this.currentSport,
  });

  static const Color _kBrandPink = Color(0xFFFA2E72);
  static const Color _kSlate200 = Color(0xFFE2E8F0);
  static const Color _kSlate600 = Color(0xFF475569);

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Container(
      height: 46,
      margin: const EdgeInsets.only(top: 2, bottom: 2),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: SportProvider.allSports.length,
        itemBuilder: (context, index) {
          final sport = SportProvider.allSports[index];
          final isSelected = currentSport.type == sport.type;

          return Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 4),
            child: Semantics(
              button: true,
              selected: isSelected,
              label: sport.name,
              excludeSemantics: true,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    if (currentSport.type != sport.type) {
                      // Clear all search results when switching sports
                      Provider.of<PlayerProvider>(context, listen: false)
                          .clearSearch();
                      Provider.of<TtPlayerProvider>(context, listen: false)
                          .clearSearch();
                      Provider.of<FootballNationalTeamProvider>(context,
                              listen: false)
                          .clearSearch();
                      Provider.of<BasketballNationalTeamProvider>(context,
                              listen: false)
                          .clearSearch();

                      sportProvider.setSport(sport);
                    }
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 38,
                    ),
                    child: AnimatedContainer(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected ? _kBrandPink : Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isSelected ? _kBrandPink : _kSlate200,
                        ),
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: _kBrandPink.withValues(alpha: 0.25),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            sport.icon,
                            color: isSelected ? Colors.white : _kSlate600,
                            size: 18,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            sport.name,
                            style: TextStyle(
                              color: isSelected ? Colors.white : _kSlate600,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── Data holder ───────────────────────────────────────────────────────────────
class _NavDef {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final Color accent;
  const _NavDef(this.icon, this.activeIcon, this.label, this.accent);
}

// ── Side rail for wide screens ────────────────────────────────────────────────
class _SideRail extends StatelessWidget {
  final int selectedIndex;
  final List<_NavDef> navItems;
  final ValueChanged<int> onTap;
  final Sport currentSport;

  const _SideRail({
    required this.selectedIndex,
    required this.navItems,
    required this.onTap,
    required this.currentSport,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 210,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          right: BorderSide(color: Color(0xFFF1F5F9)),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 24),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Icon(Icons.sports_tennis, color: Color(0xFFFA2E72), size: 22),
                  SizedBox(width: 8),
                  Text(
                    'SportsSearch',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            ...List.generate(
              navItems.length,
              (i) => _SideRailItem(
                def: navItems[i],
                accentColor: currentSport.accentColor,
                isSelected: selectedIndex == i,
                onTap: () => onTap(i),
              ),
            ),
            const Spacer(),
            if (kIsWeb)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                child: Text(
                  'SportsSearch\nWeb Edition',
                  style: TextStyle(
                    fontSize: 10,
                    color: Color(0xFF94A3B8),
                    height: 1.5,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SideRailItem extends StatelessWidget {
  final _NavDef def;
  final Color accentColor;
  final bool isSelected;
  final VoidCallback onTap;

  const _SideRailItem({
    required this.def,
    required this.accentColor,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: isSelected,
      label: def.label,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: AnimatedContainer(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color:
                      isSelected ? const Color(0xFFFDF2F4) : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Icon(
                      isSelected ? def.activeIcon : def.icon,
                      size: 20,
                      color: isSelected ? accentColor : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        def.label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? accentColor
                              : const Color(0xFF64748B),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Bottom nav item (Instagram floating pill style) ──────────────────────────
class _BottomNavItem extends StatelessWidget {
  final _NavDef def;
  final Color accentColor;
  final Color activeBg;
  final bool isSelected;
  final VoidCallback onTap;

  const _BottomNavItem({
    required this.def,
    required this.accentColor,
    required this.activeBg,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      selected: isSelected,
      label: def.label,
      excludeSemantics: true,
      child: Tooltip(
        message: def.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(999),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              child: Center(
                widthFactor: 1.0,
                heightFactor: 1.0,
                child: AnimatedContainer(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? activeBg : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Icon(
                    isSelected ? def.activeIcon : def.icon,
                    color: isSelected ? accentColor : const Color(0xFF0F172A),
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
