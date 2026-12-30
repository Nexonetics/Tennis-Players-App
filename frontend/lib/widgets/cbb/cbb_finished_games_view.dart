/// Finished NCAA College Basketball games view with historical ESPN
/// scoreboard results grouped by US Eastern date, team search, and
/// day-by-day expansion up to 14 days back.
///
/// Mirrors `FinishedGames` in `web/src/app/college-basketball/page.tsx`.
library;

import 'package:flutter/material.dart';
import '../../models/college_basketball.dart';
import '../../providers/college_basketball_provider.dart';
import '../../services/cbb_live_scores_service.dart';
import 'cbb_game_card.dart';
import 'cbb_kalshi_panel.dart';
import 'cbb_result_card.dart';
import 'cbb_shared_widgets.dart';

class CbbFinishedGamesView extends StatefulWidget {
  final CollegeBasketballProvider provider;

  const CbbFinishedGamesView({super.key, required this.provider});

  @override
  State<CbbFinishedGamesView> createState() => _CbbFinishedGamesViewState();
}

class _CbbFinishedGamesViewState extends State<CbbFinishedGamesView> {
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController =
        TextEditingController(text: widget.provider.finishedQuery);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final sections = provider.finishedSections;
    final teamsById = provider.teamsById;
    final query = provider.finishedQuery.trim();
    final nextDayLabel = provider.nextFinishedDayLabel;
    final kalshiGames = provider.activeKalshiGames;
    final allBoardGames = <FinishedBoardGame>[
      for (final s in sections) ...s.boardGames,
    ];

    if (_searchController.text != provider.finishedQuery) {
      _searchController.value = TextEditingValue(
        text: provider.finishedQuery,
        selection:
            TextSelection.collapsed(offset: provider.finishedQuery.length),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 560;
            const caption = Text(
              'Final Division I scores from ESPN (US Eastern dates).',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: CbbColors.slate600,
              ),
            );
            final searchBox = _FinishedSearchBox(
              controller: _searchController,
              query: provider.finishedQuery,
              onChanged: provider.setFinishedQuery,
            );

            if (wide) {
              return Row(
                children: [
                  const Expanded(child: caption),
                  const SizedBox(width: 12),
                  SizedBox(width: 240, child: searchBox),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                caption,
                const SizedBox(height: 10),
                searchBox,
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        if (kalshiGames.isNotEmpty && allBoardGames.isNotEmpty) ...[
          CbbKalshiScorecard(
            games: allBoardGames,
            kalshiGames: kalshiGames,
          ),
          const SizedBox(height: 16),
        ],
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 20),
          _FinishedDayBlock(
            section: sections[i],
            query: query,
            teamsById: teamsById,
            onRetry: provider.retryFinishedGames,
            isPlayers: provider.isTennis,
            isCollege: provider.sport.isCollege,
            provider: provider,
          ),
        ],
        if (nextDayLabel != null) ...[
          const SizedBox(height: 18),
          Center(
            child: OutlinedButton(
              onPressed: provider.loadMoreFinishedDays,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: CbbColors.slate700,
                minimumSize: const Size(48, 48),
                side: const BorderSide(color: CbbColors.slate200),
                shape: const StadiumBorder(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              ),
              child: Text(
                'Show results from $nextDayLabel',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _FinishedSearchBox extends StatelessWidget {
  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onChanged;

  const _FinishedSearchBox({
    required this.controller,
    required this.query,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: CbbColors.slate200),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: const TextStyle(fontSize: 14, color: CbbColors.slate900),
        decoration: InputDecoration(
          hintText: 'Search team',
          hintStyle: const TextStyle(fontSize: 14, color: CbbColors.slate500),
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 18,
            color: CbbColors.slate500,
          ),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear team search',
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: CbbColors.slate500,
                  ),
                )
              : null,
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
    );
  }
}

class _FinishedDayBlock extends StatelessWidget {
  final FinishedDaySection section;
  final String query;
  final Map<String, CbbTeam> teamsById;
  final Future<void> Function() onRetry;
  final bool isPlayers;
  final bool isCollege;
  final CollegeBasketballProvider provider;

  const _FinishedDayBlock({
    required this.section,
    required this.query,
    required this.teamsById,
    required this.onRetry,
    this.isPlayers = false,
    this.isCollege = true,
    required this.provider,
  });

  @override
  Widget build(BuildContext context) {
    final dayLabel = formatEspnDay(section.day);
    final countText = query.isNotEmpty
        ? '${section.shownCount} of ${section.totalCount} finished'
        : '${section.totalCount} finished';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    dayLabel,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: CbbColors.slate900,
                    ),
                  ),
                ),
              ),
              if (section.status == FinishedDayStatus.ok)
                Text(
                  countText,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.slate600,
                  ),
                ),
            ],
          ),
        ),
        if (section.status == FinishedDayStatus.loading)
          Semantics(
            liveRegion: true,
            child: CbbCard(
              padding: const EdgeInsets.all(20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: CbbColors.pink,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      'Loading scores for $dayLabel…',
                      style: const TextStyle(
                        fontSize: 13,
                        color: CbbColors.slate600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (section.status == FinishedDayStatus.error)
          Semantics(
            liveRegion: true,
            child: CbbCard(
              padding: const EdgeInsets.all(16),
              backgroundColor: CbbColors.rose50,
              borderColor: CbbColors.pinkBorder,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Could not load ESPN scores for $dayLabel.',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: CbbColors.rose700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: onRetry,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: CbbColors.rose700,
                      side: const BorderSide(color: CbbColors.pinkBorder),
                    ),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          )
        else if (section.totalCount == 0)
          const CbbCard(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: Center(
              child: Text(
                'No completed Division I games recorded on this date.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: CbbColors.slate600,
                ),
              ),
            ),
          )
        else if (section.shownCount == 0)
          CbbCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: Center(
              child: Text(
                'No finished games match “$query”.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: CbbColors.slate600,
                ),
              ),
            ),
          )
        else ...[
          if (section.boardGames.isNotEmpty) ...[
            Semantics(
              header: true,
              child: const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'ON THE ODDS BOARD',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: CbbColors.slate600,
                  ),
                ),
              ),
            ),
            for (var i = 0; i < section.boardGames.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              CbbGameCard(
                key: ValueKey('finished-board-${section.boardGames[i].game.id}'),
                game: section.boardGames[i].game,
                prediction: section.boardGames[i].prediction,
                started: true,
                live: section.boardGames[i].live,
                isPlayers: isPlayers,
                kalshiGame:
                    provider.kalshiGameFor(section.boardGames[i].game.id),
                kalshiDetail:
                    provider.kalshiDetailFor(section.boardGames[i].game.id),
                isKalshiDetailLoading:
                    provider.isKalshiDetailLoading(section.boardGames[i].game.id),
                hasKalshiDetailLoaded:
                    provider.hasKalshiDetailLoaded(section.boardGames[i].game.id),
                onLoadKalshiDetail: () =>
                    provider.loadKalshiGameDetail(section.boardGames[i].game.id),
              ),
            ],
            if (section.otherResults.isNotEmpty) const SizedBox(height: 16),
          ],
          if (section.otherResults.isNotEmpty) ...[
            Semantics(
              header: true,
              child: const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'OTHER DIVISION I RESULTS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: CbbColors.slate600,
                  ),
                ),
              ),
            ),
            _ResultsResponsiveGrid(
              games: section.otherResults,
              teamsById: teamsById,
            ),
          ],
        ],
      ],
    );
  }
}

class _ResultsResponsiveGrid extends StatelessWidget {
  final List<EspnCbbGame> games;
  final Map<String, CbbTeam> teamsById;

  const _ResultsResponsiveGrid({
    required this.games,
    required this.teamsById,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCols = constraints.maxWidth >= 680;
        if (!twoCols) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < games.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                CbbResultCard(
                  key: ValueKey('result-${games[i].id}'),
                  game: games[i],
                  teamsById: teamsById,
                ),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < games.length; i += 2) {
          final first = games[i];
          final second = i + 1 < games.length ? games[i + 1] : null;
          if (i > 0) rows.add(const SizedBox(height: 12));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: CbbResultCard(
                      key: ValueKey('result-${first.id}'),
                      game: first,
                      teamsById: teamsById,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: second != null
                        ? CbbResultCard(
                            key: ValueKey('result-${second.id}'),
                            game: second,
                            teamsById: teamsById,
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}
