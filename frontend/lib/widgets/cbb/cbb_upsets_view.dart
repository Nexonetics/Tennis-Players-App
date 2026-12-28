/// Upsets view showing odds-board games where the betting favorite is
/// trailing (live) or lost (final) over the last two Eastern days.
///
/// Mirrors `UpsetGames` in `web/src/components/odds/OddsBoard.tsx`.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../providers/college_basketball_provider.dart';
import 'cbb_game_card.dart';
import 'cbb_shared_widgets.dart';

class CbbUpsetsView extends StatelessWidget {
  final CollegeBasketballProvider provider;

  const CbbUpsetsView({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    final liveUpsets = provider.liveUpsets;
    final finalUpsets = provider.finalUpsets;
    final isEmpty = liveUpsets.isEmpty && finalUpsets.isEmpty;
    final loading = provider.upsetsLoading;
    final refreshing = provider.isRefreshingUpsets;
    final updatedAt = provider.upsetsUpdatedAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 560;
            const caption = Text(
              'Games where the betting favorite is trailing or lost, from the last $kFinishedInitialDays days. Live scores refresh every minute.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: CbbColors.slate600,
              ),
            );
            final refreshRow = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (updatedAt != null) ...[
                  Text(
                    'Updated ${DateFormat('h:mm:ss a').format(updatedAt.toLocal())}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: CbbColors.slate500,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                OutlinedButton.icon(
                  onPressed: refreshing ? null : provider.refreshUpsets,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: CbbColors.slate700,
                    minimumSize: const Size(44, 40),
                    side: const BorderSide(color: CbbColors.slate200),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                  icon: refreshing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: CbbColors.pink,
                          ),
                        )
                      : const Icon(Icons.refresh_rounded, size: 15),
                  label: Text(
                    refreshing ? 'Refreshing…' : 'Refresh',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            );

            if (wide) {
              return Row(
                children: [
                  const Expanded(child: caption),
                  const SizedBox(width: 12),
                  refreshRow,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                caption,
                const SizedBox(height: 10),
                refreshRow,
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        if (isEmpty)
          CbbCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
            child: Center(
              child: loading
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: CbbColors.pink,
                          ),
                        ),
                        SizedBox(width: 10),
                        Text(
                          'Loading scores…',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: CbbColors.slate500,
                          ),
                        ),
                      ],
                    )
                  : const Text(
                      'No upsets right now. Every favorite is leading or won.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: CbbColors.slate700,
                      ),
                    ),
            ),
          )
        else ...[
          if (liveUpsets.isNotEmpty) ...[
            _UpsetSectionHeader(
              title: 'Happening now',
              count: liveUpsets.length,
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < liveUpsets.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              CbbGameCard(
                key: ValueKey('upset-live-${liveUpsets[i].game.id}'),
                game: liveUpsets[i].game,
                prediction: liveUpsets[i].prediction,
                started: true,
                live: liveUpsets[i].live,
                isPlayers: provider.isTennis,
              ),
            ],
            if (finalUpsets.isNotEmpty) const SizedBox(height: 20),
          ],
          if (finalUpsets.isNotEmpty) ...[
            _UpsetSectionHeader(
              title: 'Final',
              count: finalUpsets.length,
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < finalUpsets.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              CbbGameCard(
                key: ValueKey('upset-final-${finalUpsets[i].game.id}'),
                game: finalUpsets[i].game,
                prediction: finalUpsets[i].prediction,
                started: true,
                live: finalUpsets[i].live,
                isPlayers: provider.isTennis,
              ),
            ],
          ],
        ],
      ],
    );
  }
}

class _UpsetSectionHeader extends StatelessWidget {
  final String title;
  final int count;

  const _UpsetSectionHeader({required this.title, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(bottom: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: CbbColors.slate100)),
      ),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: CbbColors.slate900,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: CbbColors.slate400,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
