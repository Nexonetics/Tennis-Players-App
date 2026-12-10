/// Compact Division I final score card for games not on the sportsbook odds
/// board.
///
/// Mirrors `ResultCard` in `web/src/app/college-basketball/page.tsx`.
library;

import 'package:flutter/material.dart';
import '../../models/college_basketball.dart';
import '../../services/cbb_live_scores_service.dart';
import 'cbb_shared_widgets.dart';

class CbbResultCard extends StatelessWidget {
  final EspnCbbGame game;
  final Map<String, CbbTeam> teamsById;

  const CbbResultCard({
    super.key,
    required this.game,
    required this.teamsById,
  });

  @override
  Widget build(BuildContext context) {
    final awayMeta = teamsById[game.awayId];
    final homeMeta = teamsById[game.homeId];
    final awayWon = game.winner == CbbSide.away;
    final homeWon = game.winner == CbbSide.home;
    final noWinner = game.winner == null;

    final statusLabel =
        (game.status.isNotEmpty ? game.status : 'Final').toUpperCase();

    return CbbCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 20,
      borderColor: CbbColors.slate200.withValues(alpha: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: CbbColors.slate900,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusLabel,
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  formatShortTipoff(game.startsAt),
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.slate500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _ResultTeamRow(
            name: _resolveName(awayMeta, game.awayTeam),
            logo: awayMeta?.logo ?? game.awayTeam.logo,
            record: game.awayTeam.record ?? awayMeta?.record,
            score: game.away,
            won: awayWon || noWinner,
            showWinnerSemantics: awayWon,
          ),
          const SizedBox(height: 8),
          _ResultTeamRow(
            name: _resolveName(homeMeta, game.homeTeam),
            logo: homeMeta?.logo ?? game.homeTeam.logo,
            record: game.homeTeam.record ?? homeMeta?.record,
            score: game.home,
            won: homeWon || noWinner,
            showWinnerSemantics: homeWon,
          ),
        ],
      ),
    );
  }

  String _resolveName(CbbTeam? meta, EspnCbbTeam team) {
    if (meta != null && meta.name.isNotEmpty) return meta.name;
    if (team.shortName.isNotEmpty) return team.shortName;
    if (team.name.isNotEmpty) return team.name;
    return 'Unknown team';
  }
}

class _ResultTeamRow extends StatelessWidget {
  final String name;
  final String? logo;
  final String? record;
  final int? score;
  final bool won;
  final bool showWinnerSemantics;

  const _ResultTeamRow({
    required this.name,
    required this.logo,
    required this.record,
    required this.score,
    required this.won,
    required this.showWinnerSemantics,
  });

  @override
  Widget build(BuildContext context) {
    final scoreText = score?.toString() ?? '–';
    return Row(
      children: [
        CbbTeamLogo(src: logo, name: name, size: 28),
        const SizedBox(width: 8),
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: won ? CbbColors.slate900 : CbbColors.slate600,
                  ),
                ),
              ),
              if (record != null && record!.isNotEmpty) ...[
                const SizedBox(width: 5),
                Text(
                  '($record)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: CbbColors.slate500,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          scoreText,
          semanticsLabel:
              showWinnerSemantics && score != null ? '$scoreText, winner' : null,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: won ? CbbColors.slate900 : CbbColors.slate500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
