/// Displays the strongest betting leans across all upcoming games.
///
/// Mirrors `web/src/components/cbb/TopLeans.tsx`.
library;

import 'package:flutter/material.dart';
import '../../domain/cbb_model.dart';
import '../../models/college_basketball.dart';
import '../../providers/college_basketball_provider.dart';
import 'cbb_shared_widgets.dart';

class CbbTopLeansSection extends StatelessWidget {
  final List<CbbLeanEntry> entries;
  final int upcomingCount;
  final ValueChanged<String> onSelectGame;
  final int maxShown;

  const CbbTopLeansSection({
    super.key,
    required this.entries,
    required this.upcomingCount,
    required this.onSelectGame,
    this.maxShown = 6,
  });

  @override
  Widget build(BuildContext context) {
    final shown = entries.take(maxShown).toList();

    return CbbCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, color: CbbColors.pink, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: const Text(
                    "Today's betting leans",
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: CbbColors.slate900,
                    ),
                  ),
                ),
              ),
              if (entries.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: CbbColors.slate50,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: CbbColors.slate200),
                  ),
                  child: Text(
                    '${entries.length} across all games',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: CbbColors.slate500,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.balance_rounded,
                    size: 16,
                    color: CbbColors.slate500,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    upcomingCount == 0
                        ? 'Every game in this odds snapshot has tipped off. New leans arrive with the next daily odds pull (around 4pm IST, early morning ET).'
                        : "No strong leans in the current lines: the sportsbooks' prices look fair for every upcoming game.",
                    style: const TextStyle(
                      fontSize: 13,
                      color: CbbColors.slate500,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 880
                    ? 3
                    : constraints.maxWidth >= 540
                        ? 2
                        : 1;
                final rows = <Widget>[];
                for (var i = 0; i < shown.length; i += columns) {
                  final rowItems = shown.sublist(
                    i,
                    (i + columns).clamp(0, shown.length),
                  );
                  rows.add(
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var col = 0; col < columns; col++) ...[
                            if (col > 0) const SizedBox(width: 10),
                            Expanded(
                              child: col < rowItems.length
                                  ? _LeanTile(
                                      entry: rowItems[col],
                                      onTap: () =>
                                          onSelectGame(rowItems[col].game.id),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                  if (i + columns < shown.length) {
                    rows.add(const SizedBox(height: 10));
                  }
                }
                return Column(children: rows);
              },
            ),
          if (entries.length > shown.length) ...[
            const SizedBox(height: 10),
            Text(
              'Showing the ${shown.length} strongest. Every lean is also shown on its game below.',
              style: const TextStyle(
                fontSize: 11,
                color: CbbColors.slate500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LeanTile extends StatelessWidget {
  final CbbLeanEntry entry;
  final VoidCallback onTap;

  const _LeanTile({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final game = entry.game;
    final lean = entry.lean;
    final awayName = cbbTeamName(game, CbbSide.away);
    final homeName = cbbTeamName(game, CbbSide.home);

    return Material(
      color: CbbColors.emerald50.withValues(alpha: 0.75),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: CbbColors.emerald100),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lean.kind.label.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: CbbColors.emerald700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    lean.label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: CbbColors.emerald950,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    lean.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: CbbColors.emerald950.withValues(alpha: 0.75),
                      height: 1.3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  CbbTeamLogo(src: game.away.logo, name: awayName, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$awayName @ $homeName · ${formatShortTipoff(game.commenceTime)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: CbbColors.slate500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const ExcludeSemantics(
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: CbbColors.emerald700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
