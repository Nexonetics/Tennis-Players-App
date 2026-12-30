/// College Basketball Odds screen featuring daily lines, live ESPN scores,
/// betting leans, win-loss predictions, multi-book comparisons, and D-I team records.
///
/// Mirrors `web/src/app/college-basketball/page.tsx`.
library;

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/college_basketball.dart';
import '../providers/college_basketball_provider.dart';
import '../services/cbb_live_scores_service.dart';
import '../widgets/cbb/cbb_finished_games_view.dart';
import '../widgets/cbb/cbb_game_card.dart';
import '../widgets/cbb/cbb_mismatch_view.dart';
import '../widgets/cbb/cbb_rankings_view.dart';
import '../widgets/cbb/cbb_result_card.dart';
import '../widgets/cbb/cbb_shared_widgets.dart';
import '../widgets/cbb/cbb_standings_view.dart';
import '../widgets/cbb/cbb_top_leans_section.dart';
import '../widgets/cbb/cbb_upsets_view.dart';
import '../widgets/cbb/kalshi_tennis_view.dart';

class CollegeOddsScreen extends StatefulWidget {
  final bool isActive;

  const CollegeOddsScreen({
    super.key,
    this.isActive = true,
  });

  @override
  State<CollegeOddsScreen> createState() => _CollegeOddsScreenState();
}

class _CollegeOddsScreenState extends State<CollegeOddsScreen>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _gameKeys = {};
  String? _highlightedGameId;
  Timer? _highlightTimer;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<CollegeBasketballProvider>();
      if (widget.isActive) {
        provider.loadInitialData();
      }
      _syncPolling(provider);
    });
  }

  @override
  void didUpdateWidget(covariant CollegeOddsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final provider = context.read<CollegeBasketballProvider>();
        if (widget.isActive && !provider.hasAttemptedLoad) {
          provider.loadInitialData();
        }
        _syncPolling(provider);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (mounted) {
      _syncPolling(context.read<CollegeBasketballProvider>());
    }
  }

  void _syncPolling(CollegeBasketballProvider provider) {
    final active =
        widget.isActive && _lifecycleState == AppLifecycleState.resumed;
    provider.setScreenActive(active);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _highlightTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyForGame(String id) =>
      _gameKeys.putIfAbsent(id, () => GlobalKey());

  Future<void> _scrollToGame(String gameId) async {
    final provider = context.read<CollegeBasketballProvider>();
    provider.ensureGameVisibleForLean(gameId);

    setState(() => _highlightedGameId = gameId);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlightedGameId = null);
    });

    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final key = _gameKeys[gameId];
    if (key?.currentContext != null) {
      await Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
      return;
    }

    final visible = provider.visibleGames;
    final idx = visible.indexWhere((a) => a.game.id == gameId);
    if (idx < 0 || !_scrollController.hasClients) return;

    final maxScroll = _scrollController.position.maxScrollExtent;
    final ratio = visible.length <= 1 ? 0.0 : idx / (visible.length - 1);
    _scrollController.jumpTo((maxScroll * ratio).clamp(0.0, maxScroll));

    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final ctx = _gameKeys[gameId]?.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: 0.08,
      );
    }
  }

  Future<void> _handleFetchLatestOdds(
    CollegeBasketballProvider provider,
  ) async {
    String? key = provider.sessionAdminKey;
    if (key == null || key.isEmpty) {
      key = await _promptForAdminKey(context);
      if (key == null || key.trim().isEmpty || !mounted) return;
    }
    await provider.fetchLatestOdds(key.trim());
  }

  Future<String?> _promptForAdminKey(BuildContext context) {
    return showDialog<String>(
      context: context,
      builder: (_) => const _AdminPasswordDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<CollegeBasketballProvider>(context);
    final league = provider.activeLeague;
    final bottomInset = MediaQuery.paddingOf(context).bottom + 112;

    return RefreshIndicator(
      color: CbbColors.pink,
      onRefresh: provider.refreshFromBackend,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SportSelectorBar(
                    selected: provider.sport,
                    onChanged: provider.setSport,
                  ),
                  if (!provider.sport.isKalshiTennis) ...[
                    const SizedBox(height: 12),
                    _TopControlBar(
                      provider: provider,
                      onFetchPressed: () => _handleFetchLatestOdds(provider),
                    ),
                    if (provider.refreshNotice != null) ...[
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          provider.refreshNotice!.text,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: provider.refreshNotice!.ok
                                ? CbbColors.emerald700
                                : CbbColors.rose700,
                          ),
                        ),
                      ),
                    ],
                  ],
                  const SizedBox(height: 14),
                ],
              ),
            ),
          ),
          if (provider.sport.isKalshiTennis)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottomInset),
              sliver: SliverToBoxAdapter(
                child: KalshiTennisView(provider: provider),
              ),
            )
          else if (provider.isLoading && provider.data == null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: CbbColors.pink),
                    const SizedBox(height: 12),
                    Text(
                      'Loading ${provider.sport.dataLabel} data...',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: CbbColors.slate600,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (league == null)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottomInset),
              sliver: SliverToBoxAdapter(
                child: CbbCard(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    children: [
                      Text(
                        'No ${provider.sport.dataLabel} data yet.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: CbbColors.slate700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        provider.loadError ??
                            (provider.sport.isCollege
                                ? 'Pull down to retry or run the scraper to pull odds and records.'
                                : 'Odds and records arrive with the next daily pull (around 8:45am ET).'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13,
                          color: CbbColors.slate500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            // League title & updated timestamps
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      Text(
                        league.season != null && league.season!.isNotEmpty
                            ? '${league.title} · ${league.season}'
                            : league.title,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: CbbColors.slate700,
                        ),
                      ),
                      if (provider.tab == CbbTab.teams)
                        Text(
                          'Odds updated ${provider.timeAgo(league.oddsUpdatedAt)}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: CbbColors.slate600,
                          ),
                        ),
                      Text(
                        '${provider.isTennis ? 'Rankings' : 'Records'} updated ${provider.timeAgo(league.recordsUpdatedAt)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: CbbColors.slate600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            if (provider.tab == CbbTab.games)
              ..._buildGamesSlivers(context, provider, league)
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(
                  child: provider.isTennis
                      ? CbbRankingsView(
                          key: ValueKey('rankings-${league.oddsSportKey}'),
                          provider: provider,
                        )
                      : CbbStandingsView(
                          key: ValueKey(league.oddsSportKey),
                          provider: provider,
                        ),
                ),
              ),

            // Footer disclaimer
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 18, 16, bottomInset),
              sliver: SliverToBoxAdapter(
                child: _FooterDisclaimer(
                  data: provider.data,
                  isPlayers: provider.isTennis,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildGamesSlivers(
    BuildContext context,
    CollegeBasketballProvider provider,
    CbbLeague league,
  ) {
    final subTabBarSliver = SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      sliver: SliverToBoxAdapter(
        child: _GamesSubTabBar(
          value: provider.gamesSubTab,
          onChanged: provider.setGamesSubTab,
        ),
      ),
    );

    if (provider.gamesSubTab == CbbGamesSubTab.finished) {
      return [
        subTabBarSliver,
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: CbbFinishedGamesView(
              key: ValueKey('finished-${league.oddsSportKey}'),
              provider: provider,
            ),
          ),
        ),
      ];
    }

    if (provider.gamesSubTab == CbbGamesSubTab.upsets) {
      return [
        subTabBarSliver,
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: CbbUpsetsView(
              key: ValueKey('upsets-${league.oddsSportKey}'),
              provider: provider,
            ),
          ),
        ),
      ];
    }

    if (provider.gamesSubTab == CbbGamesSubTab.mismatch) {
      return [
        subTabBarSliver,
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: CbbMismatchView(
              key: ValueKey('mismatch-${league.oddsSportKey}'),
              provider: provider,
            ),
          ),
        ),
      ];
    }

    final noLines = provider.noLinesGames;
    final noLinesSliver = noLines.isEmpty
        ? null
        : SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            sliver: SliverToBoxAdapter(
              child: _NoLinesSection(
                games: noLines,
                teamsById: provider.teamsById,
                oddsSportKey: league.oddsSportKey,
              ),
            ),
          );

    if (league.oddsStatus == CbbOddsStatus.inactive) {
      return [
        subTabBarSliver,
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: CbbCard(
              padding: const EdgeInsets.all(28),
              child: Column(
                children: [
                  Text(
                    'No ${league.title} betting lines are posted right now.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: CbbColors.slate700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    provider.isTennis
                        ? 'The Odds API only has tennis odds while a Grand Slam, Masters or bigger 500 event is being played; they appear here once the next one starts. Rankings are still current — see the Rankings tab.'
                        : 'The Odds API has no active games for this league. Team records are still current — see the Team Records tab.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: CbbColors.slate500,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: () => provider.setTab(CbbTab.teams),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: CbbColors.pinkDark,
                          side: const BorderSide(color: CbbColors.pinkBorder),
                          shape: const StadiumBorder(),
                        ),
                        child: Text(
                          provider.isTennis
                              ? 'View Rankings'
                              : 'View Team Records',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: provider.showFinishedGames,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          foregroundColor: CbbColors.slate700,
                          side: const BorderSide(color: CbbColors.slate200),
                          shape: const StadiumBorder(),
                        ),
                        child: const Text(
                          'See finished games →',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (noLinesSliver != null) noLinesSliver,
      ];
    }

    final isLiveTab = provider.gamesSubTab == CbbGamesSubTab.live;
    final upcoming = isLiveTab ? provider.liveGames : provider.upcomingGames;
    final otherCount =
        isLiveTab ? provider.upcomingGames.length : provider.liveGames.length;
    final finishedCount = provider.finishedBoardCount;
    if (upcoming.isEmpty) {
      return [
        subTabBarSliver,
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: CbbCard(
              padding: const EdgeInsets.all(28),
              child: Column(
                children: [
                  Text(
                    isLiveTab
                        ? 'No ${league.title} games are live right now.'
                        : finishedCount > 0 && otherCount == 0
                            ? 'All $finishedCount ${finishedCount == 1 ? 'game has' : 'games have'} finished.'
                            : 'No upcoming games in the latest odds pull.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: CbbColors.slate700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isLiveTab
                        ? 'Games move here once they start, with live scores from ESPN.'
                        : finishedCount > 0 && otherCount == 0
                            ? 'Full scores and records are on the Finished tab.'
                            : 'Odds last pulled ${provider.timeAgo(league.oddsUpdatedAt)}.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      color: CbbColors.slate500,
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton(
                    onPressed: otherCount > 0
                        ? () => provider.setGamesSubTab(
                              isLiveTab
                                  ? CbbGamesSubTab.upcoming
                                  : CbbGamesSubTab.live,
                            )
                        : provider.showFinishedGames,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: CbbColors.pinkDark,
                      side: const BorderSide(color: CbbColors.pinkBorder),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      otherCount > 0
                          ? (isLiveTab
                              ? 'See upcoming games →'
                              : 'See live games →')
                          : 'See finished games →',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (noLinesSliver != null) noLinesSliver,
      ];
    }

    final visible = provider.visibleGames;
    final counts = provider.filterCounts;

    return [
      subTabBarSliver,
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _OddsFreshnessBanner(provider: provider, league: league),
              if (!isLiveTab) ...[
                const SizedBox(height: 14),
                CbbTopLeansSection(
                  entries: provider.topLeans,
                  upcomingCount: provider.upcomingGamesCount,
                  onSelectGame: _scrollToGame,
                ),
                const SizedBox(height: 14),
                _FiltersAndSortBar(provider: provider, counts: counts),
              ],
              if (finishedCount > 0) ...[
                const SizedBox(height: 10),
                _FinishedMovedBanner(
                  count: finishedCount,
                  onTap: provider.showFinishedGames,
                ),
              ],
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
      if (visible.isEmpty)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: CbbCard(
              padding: const EdgeInsets.all(28),
              child: const Center(
                child: Text(
                  'No games match this filter right now.',
                  style: TextStyle(fontSize: 13, color: CbbColors.slate500),
                ),
              ),
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = visible[index];
                final game = item.game;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: CbbGameCard(
                    key: _keyForGame(game.id),
                    game: game,
                    prediction: item.prediction,
                    started: item.started,
                    live: provider.liveScores[game.id],
                    highlighted: _highlightedGameId == game.id,
                    isPlayers: provider.isTennis,
                    kalshiGame: provider.kalshiGameFor(game.id),
                    kalshiDetail: provider.kalshiDetailFor(game.id),
                    isKalshiDetailLoading:
                        provider.isKalshiDetailLoading(game.id),
                    hasKalshiDetailLoaded:
                        provider.hasKalshiDetailLoaded(game.id),
                    onLoadKalshiDetail: () =>
                        provider.loadKalshiGameDetail(game.id),
                  ),
                );
              },
              childCount: visible.length,
            ),
          ),
        ),
      if (provider.filter == CbbGameFilter.all && noLinesSliver != null)
        noLinesSliver,
    ];
  }
}

class _AdminPasswordDialog extends StatefulWidget {
  const _AdminPasswordDialog();

  @override
  State<_AdminPasswordDialog> createState() => _AdminPasswordDialogState();
}

class _AdminPasswordDialogState extends State<_AdminPasswordDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      title: const Text(
        'Admin Password',
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Enter the admin password to pull fresh lines (each fetch uses Odds API credits).',
            style: TextStyle(fontSize: 13, color: CbbColors.slate600),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            obscureText: true,
            autofocus: true,
            onSubmitted: (val) => Navigator.of(context).pop(val),
            decoration: InputDecoration(
              hintText: 'Password',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          style: FilledButton.styleFrom(
            backgroundColor: CbbColors.pinkDark,
          ),
          child: const Text('Fetch odds'),
        ),
      ],
    );
  }
}

class _SportSelectorBar extends StatelessWidget {
  final OddsSport selected;
  final ValueChanged<OddsSport> onChanged;

  const _SportSelectorBar({
    required this.selected,
    required this.onChanged,
  });

  static IconData _iconFor(OddsSport sport) {
    switch (sport) {
      case OddsSport.collegeBasketball:
        return Icons.school_rounded;
      case OddsSport.nba:
        return Icons.sports_basketball_rounded;
      case OddsSport.nfl:
        return Icons.sports_football_rounded;
      case OddsSport.tennis:
        return Icons.sports_tennis_rounded;
      case OddsSport.kalshiTennis:
        return Icons.candlestick_chart_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: OddsSport.values.map((sport) {
          final isSelected = sport == selected;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              button: true,
              selected: isSelected,
              label: sport.title,
              excludeSemantics: true,
              child: Material(
                color: isSelected ? CbbColors.pinkDark : Colors.white,
                borderRadius: BorderRadius.circular(999),
                child: InkWell(
                  onTap: () => onChanged(sport),
                  borderRadius: BorderRadius.circular(999),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 40,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: isSelected
                              ? Colors.transparent
                              : CbbColors.slate200,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _iconFor(sport),
                            size: 15,
                            color: isSelected
                                ? Colors.white
                                : CbbColors.slate600,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            sport.shortLabel,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: isSelected
                                  ? Colors.white
                                  : CbbColors.slate700,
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
        }).toList(),
      ),
    );
  }
}

class _TopControlBar extends StatelessWidget {
  final CollegeBasketballProvider provider;
  final VoidCallback onFetchPressed;

  const _TopControlBar({
    required this.provider,
    required this.onFetchPressed,
  });

  @override
  Widget build(BuildContext context) {
    Widget buildTabPill({bool expand = false}) => _SegmentedPill<CbbTab>(
          value: provider.tab,
          selectedBg: CbbColors.slate900,
          expandItems: expand,
          options: [
            const (value: CbbTab.games, label: 'Games & Odds'),
            (
              value: CbbTab.teams,
              label: provider.isTennis ? 'Rankings' : 'Team Records',
            ),
          ],
          onChanged: provider.setTab,
        );

    final Widget? genderPill = provider.hasGenderToggle
        ? _SegmentedPill<CbbGender>(
            value: provider.gender,
            selectedBg: CbbColors.pinkDark,
            options: provider.isTennis
                ? const [
                    (value: CbbGender.men, label: 'ATP'),
                    (value: CbbGender.women, label: 'WTA'),
                  ]
                : const [
                    (value: CbbGender.men, label: 'Men'),
                    (value: CbbGender.women, label: 'Women'),
                  ],
            onChanged: provider.setGender,
          )
        : null;

    final fetchBtn = _FetchOddsButton(
      refreshing: provider.isRefreshing,
      onPressed: onFetchPressed,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 560) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildTabPill(expand: true),
              const SizedBox(height: 10),
              Wrap(
                alignment: genderPill != null
                    ? WrapAlignment.spaceBetween
                    : WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  if (genderPill != null) genderPill,
                  fetchBtn,
                ],
              ),
            ],
          );
        }

        return SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              buildTabPill(),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (genderPill != null) genderPill,
                  fetchBtn,
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _GamesSubTabBar extends StatelessWidget {
  final CbbGamesSubTab value;
  final ValueChanged<CbbGamesSubTab> onChanged;

  const _GamesSubTabBar({
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    const items = [
      (value: CbbGamesSubTab.upcoming, label: 'Upcoming'),
      (value: CbbGamesSubTab.live, label: 'Live'),
      (value: CbbGamesSubTab.finished, label: 'Finished'),
      (value: CbbGamesSubTab.upsets, label: 'Upsets'),
      (value: CbbGamesSubTab.mismatch, label: 'Mismatch'),
    ];

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: CbbColors.slate200),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: items.map((opt) {
            final selected = value == opt.value;
            return Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Semantics(
                button: true,
                selected: selected,
                label: opt.label,
                excludeSemantics: true,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => onChanged(opt.value),
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(8),
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: selected
                                  ? CbbColors.slate900
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                        ),
                        child: Text(
                          opt.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: selected
                                ? CbbColors.slate900
                                : CbbColors.slate600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _FinishedMovedBanner extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _FinishedMovedBanner({
    required this.count,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final noun = count == 1 ? 'game' : 'games';
    final label = '$count finished $noun moved to the Finished tab →';
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: CbbColors.slate50,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: CbbColors.slate200),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.rose700,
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

class _SegmentedPill<T> extends StatelessWidget {
  final T value;
  final Color selectedBg;
  final bool expandItems;
  final List<({T value, String label})> options;
  final ValueChanged<T> onChanged;

  const _SegmentedPill({
    required this.value,
    required this.selectedBg,
    this.expandItems = false,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: CbbColors.slate200),
      ),
      child: Row(
        mainAxisSize: expandItems ? MainAxisSize.max : MainAxisSize.min,
        children: options.map((opt) {
          final selected = value == opt.value;
          final pill = Semantics(
            button: true,
            selected: selected,
            label: opt.label,
            excludeSemantics: true,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onChanged(opt.value),
                borderRadius: BorderRadius.circular(999),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: AnimatedContainer(
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? selectedBg : Colors.transparent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Center(
                      widthFactor: expandItems ? null : 1.0,
                      child: Text(
                        opt.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: selected ? Colors.white : CbbColors.slate600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          return expandItems ? Expanded(child: pill) : pill;
        }).toList(),
      ),
    );
  }
}

class _FetchOddsButton extends StatelessWidget {
  final bool refreshing;
  final VoidCallback onPressed;

  const _FetchOddsButton({
    required this.refreshing,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: refreshing ? null : onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: CbbColors.pinkDark,
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: CbbColors.pinkBorder),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      icon: refreshing
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: CbbColors.pinkDark,
              ),
            )
          : const Icon(Icons.refresh_rounded, size: 16),
      label: Text(
        refreshing ? 'Fetching odds…' : 'Fetch latest odds',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _OddsFreshnessBanner extends StatelessWidget {
  final CollegeBasketballProvider provider;
  final CbbLeague league;

  const _OddsFreshnessBanner({
    required this.provider,
    required this.league,
  });

  @override
  Widget build(BuildContext context) {
    final updatedAt = league.oddsUpdatedAt;
    if (updatedAt == null || updatedAt.isEmpty) {
      return const SizedBox.shrink();
    }
    final stale = provider.isOddsStale(league);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: stale ? CbbColors.amber50 : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: stale ? CbbColors.amber200 : CbbColors.slate200,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                stale ? Icons.warning_amber_rounded : Icons.access_time_rounded,
                size: 16,
                color: stale ? CbbColors.amber700 : CbbColors.slate500,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  color: stale ? CbbColors.amber900 : CbbColors.slate600,
                ),
                children: [
                  TextSpan(
                    text: 'Odds as of ${formatTipoff(updatedAt)}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: ' (${provider.timeAgo(updatedAt)}). '),
                  if (stale)
                    const TextSpan(
                      text:
                          'Lines have probably moved since, so check the current price with the sportsbook before betting. ',
                    ),
                  const TextSpan(
                    text:
                        'Odds refresh once a day, around 4pm IST (early morning ET).',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FiltersAndSortBar extends StatelessWidget {
  final CollegeBasketballProvider provider;
  final Map<CbbGameFilter, int> counts;

  const _FiltersAndSortBar({
    required this.provider,
    required this.counts,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final hasKalshi = provider.activeKalshiGames.isNotEmpty;
    final filters = CbbGameFilter.values
        .where((f) => f != CbbGameFilter.kalshi || hasKalshi)
        .toList();
    final chips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: filters.map((f) {
          final selected = provider.filter == f;
          final count = counts[f] ?? 0;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              button: true,
              selected: selected,
              label: '${f.label} ($count)',
              excludeSemantics: true,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => provider.setFilter(f),
                  borderRadius: BorderRadius.circular(999),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    child: AnimatedContainer(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: selected ? CbbColors.slate900 : Colors.white,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: selected
                              ? Colors.transparent
                              : CbbColors.slate200,
                        ),
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${f.label} ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: selected
                                    ? Colors.white
                                    : CbbColors.slate600,
                              ),
                            ),
                            TextSpan(
                              text: '$count',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: selected
                                    ? Colors.white.withValues(alpha: 0.85)
                                    : CbbColors.slate500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );

    final sortPicker = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Sort',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: CbbColors.slate600,
          ),
        ),
        const SizedBox(width: 8),
        Semantics(
          label: 'Sort games by',
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: CbbColors.slate200),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<CbbGameSort>(
                value: provider.sort,
                borderRadius: BorderRadius.circular(12),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: CbbColors.slate900,
                ),
                items: CbbGameSort.values
                    .map(
                      (s) => DropdownMenuItem<CbbGameSort>(
                        value: s,
                        child: Text(s.label),
                      ),
                    )
                    .toList(),
                onChanged: (next) {
                  if (next != null) provider.setSort(next);
                },
              ),
            ),
          ),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            children: [
              Expanded(child: chips),
              const SizedBox(width: 12),
              sortPicker,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            chips,
            const SizedBox(height: 8),
            sortPicker,
          ],
        );
      },
    );
  }
}

class _NoLinesSection extends StatelessWidget {
  final List<EspnCbbGame> games;
  final Map<String, CbbTeam> teamsById;
  final String oddsSportKey;

  const _NoLinesSection({
    required this.games,
    required this.teamsById,
    required this.oddsSportKey,
  });

  String get _note {
    if (oddsSportKey.contains('ncaab')) {
      return 'Other Division I games from ESPN. Sportsbooks often skip games against non-Division I teams, and lines can appear closer to tip-off.';
    }
    if (oddsSportKey.startsWith('tennis')) {
      return 'Other singles matches from ESPN. The Odds API only covers the bigger tournaments, and lines can appear closer to the match.';
    }
    return 'Games on ESPN’s schedule that weren’t in the latest odds pull. Lines usually appear closer to the game.';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              'More games without betting lines',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: CbbColors.slate900,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${games.length}',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: CbbColors.slate400,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          _note,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: CbbColors.slate500,
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < games.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          CbbResultCard(
            key: ValueKey('no-lines-${games[i].id}'),
            game: games[i],
            teamsById: teamsById,
          ),
        ],
      ],
    );
  }
}

class _FooterDisclaimer extends StatelessWidget {
  final CollegeBasketballData? data;
  final bool isPlayers;

  const _FooterDisclaimer({
    required this.data,
    this.isPlayers = false,
  });

  @override
  Widget build(BuildContext context) {
    final oddsSrc = data?.sources.odds ?? 'The Odds API';
    final recordsSrc = data?.sources.records ?? 'ESPN';
    final modelText = isPlayers
        ? 'a ranking-points model (each player’s share of the two players’ ATP/WTA ranking points)'
        : 'a season-records model (scoring margin, win–loss and home/road records, current streak, home court)';
    final sourceLabel = isPlayers ? 'Rankings' : 'Records';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.info_outline_rounded,
              size: 14,
              color: CbbColors.slate600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            "Odds are a once-a-day snapshot from $oddsSrc and move quickly — confirm the line with the sportsbook before betting. Predictions start from the sportsbooks' average win probability (vig removed) and adjust it with $modelText; a lean is shown only when that estimate beats the best available price. These are estimates, not guarantees or betting advice — please bet responsibly. $sourceLabel from $recordsSrc.",
            style: const TextStyle(
              fontSize: 11,
              color: CbbColors.slate600,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}
