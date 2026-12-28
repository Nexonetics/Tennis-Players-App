/// Mismatch view showing odds-board games where the team with the better
/// win-loss record (or higher tennis ranking) is the moneyline underdog.
///
/// Mirrors `MismatchGames` in `web/src/components/odds/OddsBoard.tsx`.
library;

import 'package:flutter/material.dart';
import '../../providers/college_basketball_provider.dart';
import 'cbb_game_card.dart';
import 'cbb_shared_widgets.dart';

class CbbMismatchView extends StatelessWidget {
  final CollegeBasketballProvider provider;

  const CbbMismatchView({super.key, required this.provider});

  @override
  Widget build(BuildContext context) {
    final groups = provider.mismatchGroups;
    final total =
        groups.live.length + groups.upcoming.length + groups.finalGames.length;
    final isTennis = provider.isTennis;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isTennis
              ? 'Matches where the higher-ranked player is the betting underdog, from the latest odds pull. Live scores from ESPN.'
              : 'Games where the team with the better win–loss record is the betting underdog, from the latest odds pull. Live scores from ESPN.',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: CbbColors.slate600,
          ),
        ),
        const SizedBox(height: 14),
        if (total == 0)
          CbbCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
            child: Column(
              children: [
                const Text(
                  'No mismatches in the latest odds pull.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.slate700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isTennis
                      ? 'Every favorite is also the higher-ranked player.'
                      : 'Every favorite also has the better record.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: CbbColors.slate500,
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (groups.live.isNotEmpty) ...[
            _MismatchSection(
              title: 'Happening now',
              entries: groups.live,
              isPlayers: isTennis,
            ),
          ],
          if (groups.upcoming.isNotEmpty) ...[
            if (groups.live.isNotEmpty) const SizedBox(height: 20),
            _MismatchSection(
              title: 'Upcoming',
              entries: groups.upcoming,
              isPlayers: isTennis,
            ),
          ],
          if (groups.finalGames.isNotEmpty) ...[
            if (groups.live.isNotEmpty || groups.upcoming.isNotEmpty)
              const SizedBox(height: 20),
            _MismatchSection(
              title: 'Final',
              entries: groups.finalGames,
              isPlayers: isTennis,
              subtitle: isTennis
                  ? 'Higher rank won ${groups.betterRecordWins} of ${groups.finalGames.length}'
                  : 'Better record won ${groups.betterRecordWins} of ${groups.finalGames.length}',
            ),
          ],
        ],
      ],
    );
  }
}

class _MismatchSection extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<MismatchGameEntry> entries;
  final bool isPlayers;

  const _MismatchSection({
    required this.title,
    this.subtitle,
    required this.entries,
    required this.isPlayers,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.only(bottom: 6),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: CbbColors.slate100)),
          ),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: CbbColors.slate900,
                ),
              ),
              Text(
                '${entries.length}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: CbbColors.slate400,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.slate500,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          CbbGameCard(
            key: ValueKey('mismatch-$title-${entries[i].game.id}'),
            game: entries[i].game,
            prediction: entries[i].prediction,
            started: entries[i].started,
            live: entries[i].live,
            isPlayers: isPlayers,
          ),
        ],
      ],
    );
  }
}
