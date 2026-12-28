/// Prediction summary panel and side-by-side win-loss analysis breakdown.
///
/// Mirrors `web/src/components/cbb/PredictionPanel.tsx`.
library;

import 'package:flutter/material.dart';
import '../../domain/cbb_model.dart';
import '../../models/college_basketball.dart';
import 'cbb_shared_widgets.dart';

class CbbPredictionPanel extends StatelessWidget {
  final CbbGame game;
  final CbbGamePrediction prediction;
  final bool started;

  const CbbPredictionPanel({
    super.key,
    required this.game,
    required this.prediction,
    required this.started,
  });

  @override
  Widget build(BuildContext context) {
    final p = prediction;
    final away = cbbTeamName(game, CbbSide.away);
    final home = cbbTeamName(game, CbbSide.home);
    final leans = started ? const <CbbLeanItem>[] : describeLeans(game, p);
    final CbbSide? recordsPick = p.recordsHomeProb == null
        ? null
        : p.recordsHomeProb! >= 0.5
            ? CbbSide.home
            : CbbSide.away;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: CbbColors.slate50.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: CbbColors.slate200.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Pick header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'PREDICTION',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.7,
                        color: CbbColors.slate500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const ExcludeSemantics(
                          child: Icon(
                            Icons.emoji_events_rounded,
                            size: 16,
                            color: Color(0xFFB45309),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${cbbTeamName(game, p.pick)} to win',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: CbbColors.slate900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatPct(p.pickProb),
                    style: const TextStyle(
                      fontSize: 22,
                      height: 1.0,
                      fontWeight: FontWeight.w800,
                      color: CbbColors.pink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    p.confidence.label.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: CbbColors.slate500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Win-probability bar
          Semantics(
            excludeSemantics: true,
            label:
                'Win chance: $away ${formatPct(p.awayWinProb)}, $home ${formatPct(p.homeWinProb)}',
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 10,
                    child: Row(
                      children: [
                        Expanded(
                          flex: (p.awayWinProb * 1000).round().clamp(1, 999),
                          child: Container(
                            color: p.pick == CbbSide.away
                                ? CbbColors.pink
                                : CbbColors.slate300,
                          ),
                        ),
                        const SizedBox(width: 2),
                        Expanded(
                          flex: (p.homeWinProb * 1000).round().clamp(1, 999),
                          child: Container(
                            color: p.pick == CbbSide.home
                                ? CbbColors.pink
                                : CbbColors.slate300,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        '$away ${formatPct(p.awayWinProb)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: CbbColors.slate500,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '$home ${formatPct(p.homeWinProb)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: CbbColors.slate500,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Flags
          if (p.recordsDisagree || p.smallSample) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (p.recordsDisagree && recordsPick != null)
                  _FlagBadge(
                    icon: Icons.warning_amber_rounded,
                    label:
                        'Upset watch: ${p.basis == CbbPredictionBasis.rankings ? 'rankings' : 'records'} favor ${cbbTeamName(game, recordsPick)}',
                    bg: CbbColors.amber50,
                    border: CbbColors.amber100,
                    fg: CbbColors.amber800,
                  ),
                if (p.smallSample)
                  const _FlagBadge(
                    icon: Icons.hourglass_bottom_rounded,
                    label: 'Early season: small sample',
                    bg: Colors.white,
                    border: CbbColors.slate200,
                    fg: CbbColors.slate500,
                  ),
              ],
            ),
          ],

          // Reasons
          if (p.reasons.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final reason in p.reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: CbbColors.emerald600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        reason,
                        style: const TextStyle(
                          fontSize: 12,
                          color: CbbColors.slate600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],

          const SizedBox(height: 8),

          // Betting leans / status
          if (started)
            _NoticeBox(
              child: const Text(
                'Game has started, so these pre-game lines can no longer be bet. Leans hidden.',
                style: TextStyle(fontSize: 12, color: CbbColors.slate500),
              ),
            )
          else if (leans.isNotEmpty)
            Column(
              children: [
                for (var i = 0; i < leans.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _LeanDetailCard(lean: leans[i]),
                ],
              ],
            )
          else
            _NoticeBox(
              child: const Row(
                children: [
                  Icon(
                    Icons.balance_rounded,
                    size: 14,
                    color: CbbColors.slate500,
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'No betting edge: the posted prices look fair.',
                      style: TextStyle(fontSize: 12, color: CbbColors.slate500),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FlagBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bg;
  final Color border;
  final Color fg;

  const _FlagBadge({
    required this.icon,
    required this.label,
    required this.bg,
    required this.border,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoticeBox extends StatelessWidget {
  final Widget child;
  const _NoticeBox({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CbbColors.slate200),
      ),
      child: child,
    );
  }
}

class _LeanDetailCard extends StatelessWidget {
  final CbbLeanItem lean;
  const _LeanDetailCard({required this.lean});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: CbbColors.emerald50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CbbColors.emerald100),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome,
                size: 12,
                color: CbbColors.emerald700,
              ),
              const SizedBox(width: 4),
              Text(
                lean.kind.label.toUpperCase(),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.6,
                  color: CbbColors.emerald700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            lean.label,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: CbbColors.emerald950,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            lean.detail,
            style: TextStyle(
              fontSize: 11,
              color: CbbColors.emerald950.withValues(alpha: 0.78),
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class CbbAnalysisTable extends StatelessWidget {
  final CbbGame game;
  final CbbGamePrediction prediction;

  const CbbAnalysisTable({
    super.key,
    required this.game,
    required this.prediction,
  });

  @override
  Widget build(BuildContext context) {
    final p = prediction;
    final away = cbbTeamName(game, CbbSide.away);
    final home = cbbTeamName(game, CbbSide.home);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Table header
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  away.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: CbbColors.slate500,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'VS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: CbbColors.slate500,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  home.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: CbbColors.slate500,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: CbbColors.slate100),

        for (final f in p.factors) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    f.favors == CbbSide.away ? '${f.away} ▲' : f.away,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: f.favors == CbbSide.away
                          ? CbbColors.emerald700
                          : CbbColors.slate700,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    f.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: CbbColors.teal700,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    f.favors == CbbSide.home ? '▲ ${f.home}' : f.home,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: f.favors == CbbSide.home
                          ? CbbColors.emerald700
                          : CbbColors.slate700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: CbbColors.slate100),
        ],

        // Moneyline best / worst row
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              Expanded(
                child: _PriceRangeCell(
                  range: p.priceRangeFor(CbbSide.away),
                  alignRight: false,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'Moneyline\nbest / worst',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.teal700,
                  ),
                ),
              ),
              Expanded(
                child: _PriceRangeCell(
                  range: p.priceRangeFor(CbbSide.home),
                  alignRight: true,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _buildMethodologyText(home, p),
          style: const TextStyle(
            fontSize: 11,
            color: CbbColors.slate500,
            height: 1.45,
          ),
        ),
      ],
    );
  }

  String _buildMethodologyText(String home, CbbGamePrediction p) {
    final marketPart = p.marketHomeProb != null
        ? ' ($home ${formatPct(p.marketHomeProb!)})'
        : '';
    final recordsPart = p.recordsHomeProb != null
        ? ' ($home ${formatPct(p.recordsHomeProb!)})'
        : '';
    final weightPct = (p.recordsWeight * 100).round();
    return "How this pick is made: the sportsbooks' win chance$marketPart adjusted by a season-records model$recordsPart. Records count for $weightPct% at this point in the season and gain weight as teams play more games.";
  }
}

class _PriceRangeCell extends StatelessWidget {
  final CbbPriceRange range;
  final bool alignRight;

  const _PriceRangeCell({
    required this.range,
    required this.alignRight,
  });

  @override
  Widget build(BuildContext context) {
    final best = range.best;
    final worst = range.worst;
    if (best == null) {
      return Text(
        '—',
        textAlign: alignRight ? TextAlign.right : TextAlign.left,
        style: const TextStyle(color: CbbColors.slate500, fontSize: 12),
      );
    }

    final align = alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    return Column(
      crossAxisAlignment: align,
      children: [
        Semantics(
          label: 'Best ${formatOdds(best.price)} at ${best.book}',
          excludeSemantics: true,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: formatOdds(best.price),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: CbbColors.emerald700,
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                TextSpan(
                  text: ' ${best.book}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: CbbColors.slate500,
                  ),
                ),
              ],
            ),
            textAlign: alignRight ? TextAlign.right : TextAlign.left,
          ),
        ),
        if (worst != null && worst.price != best.price)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Semantics(
              label: 'Worst ${formatOdds(worst.price)} at ${worst.book}',
              excludeSemantics: true,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: formatOdds(worst.price),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: CbbColors.rose600,
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    TextSpan(
                      text: ' ${worst.book}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: CbbColors.slate500,
                      ),
                    ),
                  ],
                ),
                textAlign: alignRight ? TextAlign.right : TextAlign.left,
              ),
            ),
          ),
      ],
    );
  }
}
