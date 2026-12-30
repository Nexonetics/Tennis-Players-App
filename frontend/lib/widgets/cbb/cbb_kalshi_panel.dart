/// Kalshi prediction-market panel for game cards (win prices, spread, total,
/// futures, price history chart, player props) and finished-games scorecard.
///
/// Mirrors `web/src/components/odds/KalshiPanel.tsx`.
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/cbb_model.dart';
import '../../domain/kalshi_analysis.dart';
import '../../models/college_basketball.dart';
import '../../models/kalshi.dart';
import '../../providers/college_basketball_provider.dart';
import '../../services/cbb_live_scores_service.dart';
import 'cbb_shared_widgets.dart';

const Color _emeraldBorder = Color(0xFFA7F3D0);

CbbSide? _winnerOf(KalshiGame? k, CbbLiveScore? live) {
  if (k?.winner != null) return k!.winner;
  return live?.state == CbbLiveState.finalState ? live?.winner : null;
}

class CbbKalshiMarketSection extends StatefulWidget {
  final CbbGame game;
  final KalshiGame kalshi;
  final CbbGamePrediction? prediction;
  final CbbLiveScore? live;
  final bool started;
  final KalshiGameDetail? detail;
  final bool isDetailLoading;
  final bool hasDetailLoaded;
  final VoidCallback onLoadDetail;

  const CbbKalshiMarketSection({
    super.key,
    required this.game,
    required this.kalshi,
    required this.prediction,
    this.live,
    required this.started,
    this.detail,
    this.isDetailLoading = false,
    this.hasDetailLoaded = false,
    required this.onLoadDetail,
  });

  @override
  State<CbbKalshiMarketSection> createState() => _CbbKalshiMarketSectionState();
}

class _CbbKalshiMarketSectionState extends State<CbbKalshiMarketSection> {
  bool _open = false;
  int _propCategory = 0;

  void _toggleOpen() {
    final next = !_open;
    setState(() => _open = next);
    if (next && !widget.hasDetailLoaded && !widget.isDetailLoading) {
      widget.onLoadDetail();
    }
  }

  void _copyKalshiUrl(BuildContext context, String url) {
    if (url.isEmpty) return;
    Clipboard.setData(ClipboardData(text: url));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Kalshi link copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kalshi;
    final live = widget.live;
    final winner = _winnerOf(k, live);
    final isFinal = k.isFinal || live?.state == CbbLiveState.finalState;
    final inPlay = widget.started && !isFinal;
    if (!isFinal && k.home.prob == null && k.away.prob == null) {
      return const SizedBox.shrink();
    }

    final view = analyseKalshiGame(widget.game, k, widget.started);
    final books = widget.started ? null : widget.game.fairWinProb;
    final pre = k.pregame;

    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: CbbColors.emerald50.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _emeraldBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: CbbColors.emerald100)),
            ),
            child: Row(
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isFinal ? CbbColors.slate400 : CbbColors.emerald600,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'KALSHI · ${isFinal ? 'FINAL' : inPlay ? 'LIVE IN-GAME' : 'LIVE PRICE'}',
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: CbbColors.emerald700,
                        ),
                      ),
                      if (view.reasons.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: CbbColors.pink,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Disagrees with books',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (k.url.isNotEmpty)
                  InkWell(
                    onTap: () => _copyKalshiUrl(context, k.url),
                    borderRadius: BorderRadius.circular(6),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        'View on Kalshi ↗',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: CbbColors.emerald700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Win prices grid (away | home)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _WinPriceCell(
                    game: widget.game,
                    side: CbbSide.away,
                    kalshiSide: k.away,
                    bookProb: books?.away,
                    pre: pre,
                    isFinal: isFinal,
                    inPlay: inPlay,
                    isWinner: winner == CbbSide.away,
                  ),
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: CbbColors.emerald100,
                ),
                Expanded(
                  child: _WinPriceCell(
                    game: widget.game,
                    side: CbbSide.home,
                    kalshiSide: k.home,
                    bookProb: books?.home,
                    pre: pre,
                    isFinal: isFinal,
                    inPlay: inPlay,
                    isWinner: winner == CbbSide.home,
                  ),
                ),
              ],
            ),
          ),

          // Details rows
          if (view.reasons.isNotEmpty)
            _DetailRow(
              label: 'Disagrees',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < view.reasons.length; i++) ...[
                    if (i > 0) const SizedBox(height: 2),
                    Text(
                      view.reasons[i],
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: CbbColors.pinkDark,
                      ),
                    ),
                  ],
                ],
              ),
            ),

          if (view.spread != null && !isFinal)
            _DetailRow(
              label: 'Spread',
              child: _SpreadSummaryText(game: widget.game, spread: view.spread!),
            ),

          if (view.total != null && !isFinal)
            _DetailRow(
              label: 'Total',
              child: _TotalSummaryText(total: view.total!),
            ),

          if (k.futures != null)
            _DetailRow(
              label: k.futures!.label,
              child: Wrap(
                spacing: 8,
                runSpacing: 2,
                children: [
                  for (final side in const [CbbSide.away, CbbSide.home])
                    if (k.futures!.probFor(side) != null)
                      Text.rich(
                        TextSpan(
                          style: const TextStyle(
                            fontSize: 12,
                            color: CbbColors.slate600,
                          ),
                          children: [
                            TextSpan(text: '${cbbTeamName(widget.game, side)} '),
                            TextSpan(
                              text: formatKalshiPct(k.futures!.probFor(side)),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: CbbColors.slate900,
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),

          if (isFinal && winner != null)
            _DetailRow(
              label: 'Called it?',
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _CalledBadge(
                    label: 'Kalshi',
                    ok: pre != null ? pre.probFor(winner) > 0.5 : null,
                  ),
                  _CalledBadge(
                    label: 'Sportsbooks',
                    ok: widget.game.fairWinProb != null
                        ? widget.game.fairWinProb!.forSide(winner) > 0.5
                        : null,
                  ),
                  _CalledBadge(
                    label: 'Our model',
                    ok: widget.prediction != null
                        ? widget.prediction!.pick == winner
                        : null,
                  ),
                ],
              ),
            ),

          // Expandable price chart & player props toggle
          InkWell(
            onTap: _toggleOpen,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: CbbColors.emerald100)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${_open ? 'Hide' : 'Show'} price chart${k.props > 0 ? ' & ${k.props} player props' : ''}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: CbbColors.emerald700,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _open
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: CbbColors.emerald700,
                  ),
                ],
              ),
            ),
          ),

          if (_open)
            _KalshiDetailBody(
              game: widget.game,
              detail: widget.detail,
              isLoading: widget.isDetailLoading,
              hasLoaded: widget.hasDetailLoaded,
              selectedCategory: _propCategory,
              onSelectCategory: (idx) => setState(() => _propCategory = idx),
            ),
        ],
      ),
    );
  }
}

class _WinPriceCell extends StatelessWidget {
  final CbbGame game;
  final CbbSide side;
  final KalshiSide kalshiSide;
  final double? bookProb;
  final KalshiPregame? pre;
  final bool isFinal;
  final bool inPlay;
  final bool isWinner;

  const _WinPriceCell({
    required this.game,
    required this.side,
    required this.kalshiSide,
    required this.bookProb,
    required this.pre,
    required this.isFinal,
    required this.inPlay,
    required this.isWinner,
  });

  @override
  Widget build(BuildContext context) {
    final name = cbbTeamName(game, side);
    final prob = kalshiSide.prob;
    final gap = prob != null && bookProb != null ? prob - bookProb! : null;
    final gapPts = gap != null ? (gap.abs() * 100).round() : 0;

    final String mainPct;
    if (isFinal) {
      if (pre == null) {
        mainPct = '–';
      } else {
        final homePct = (pre!.home * 100).round();
        mainPct = '${side == CbbSide.home ? homePct : 100 - homePct}%';
      }
    } else {
      mainPct = formatKalshiPct(prob);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: CbbColors.slate600,
                  ),
                ),
              ),
              if (isWinner)
                const Icon(
                  Icons.check_rounded,
                  size: 14,
                  color: CbbColors.emerald600,
                ),
            ],
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                mainPct,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: CbbColors.slate900,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (isFinal)
                const Text(
                  'at tip-off',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.slate500,
                  ),
                )
              else if (kalshiSide.ask != null)
                Text(
                  'Yes ${(kalshiSide.ask! * 100).round()}¢',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.slate500,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          if (inPlay && pre != null) ...[
            const SizedBox(height: 2),
            Text(
              'Tip-off ${formatKalshiPct(pre!.probFor(side))} → now ${formatKalshiPct(prob)}',
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: CbbColors.slate500,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
          if (bookProb != null) ...[
            const SizedBox(height: 2),
            Text(
              'Sportsbooks ${formatKalshiPct(bookProb)}${gap != null && gapPts > 0 ? ' · ${gap > 0 ? '+' : '−'}${formatKalshiPts(gapPts)}' : ''}',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: gap != null && gap.abs() >= kKalshiWinGap
                    ? FontWeight.bold
                    : FontWeight.w500,
                color: gap != null && gap.abs() >= kKalshiWinGap
                    ? CbbColors.pink
                    : CbbColors.slate400,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final Widget child;

  const _DetailRow({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: CbbColors.emerald100)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                label.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                  color: CbbColors.emerald700.withValues(alpha: 0.75),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _SpreadSummaryText extends StatelessWidget {
  final CbbGame game;
  final KalshiSpreadView spread;

  const _SpreadSummaryText({required this.game, required this.spread});

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 12, color: CbbColors.slate600),
        children: [
          if (spread.cover != null) ...[
            TextSpan(
              text:
                  'At the books\' line (${cbbTeamName(game, spread.fav)} −${formatKalshiLine(spread.line)}), Kalshi gives ',
            ),
            TextSpan(
              text: formatKalshiPct(spread.cover),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: CbbColors.slate900,
              ),
            ),
            const TextSpan(text: ' to cover. '),
          ],
          if (spread.kalshiSide != null && spread.kalshiLine != null) ...[
            const TextSpan(text: 'Kalshi\'s line ≈ '),
            TextSpan(
              text:
                  '${cbbTeamName(game, spread.kalshiSide!)} −${formatKalshiLine(spread.kalshiLine!)}',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: CbbColors.slate900,
              ),
            ),
            const TextSpan(text: '.'),
          ],
        ],
      ),
    );
  }
}

class _TotalSummaryText extends StatelessWidget {
  final KalshiTotalView total;

  const _TotalSummaryText({required this.total});

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 12, color: CbbColors.slate600),
        children: [
          if (total.over != null && total.line != null) ...[
            TextSpan(
              text:
                  'At the books\' ${formatKalshiLine(total.line!)}, Kalshi has the over at ',
            ),
            TextSpan(
              text: formatKalshiPct(total.over),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: CbbColors.slate900,
              ),
            ),
            const TextSpan(text: '. '),
          ],
          if (total.kalshi != null) ...[
            const TextSpan(text: 'Kalshi\'s line ≈ '),
            TextSpan(
              text: formatKalshiLine(total.kalshi!),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: CbbColors.slate900,
              ),
            ),
            const TextSpan(text: '.'),
          ],
        ],
      ),
    );
  }
}

class _CalledBadge extends StatelessWidget {
  final String label;
  final bool? ok;

  const _CalledBadge({required this.label, required this.ok});

  @override
  Widget build(BuildContext context) {
    if (ok == null) {
      return Text(
        '$label –',
        style: const TextStyle(fontSize: 12, color: CbbColors.slate400),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: ok! ? CbbColors.emerald700 : CbbColors.rose600,
          ),
        ),
        const SizedBox(width: 2),
        Icon(
          ok! ? Icons.check_rounded : Icons.close_rounded,
          size: 14,
          color: ok! ? CbbColors.emerald700 : CbbColors.rose600,
        ),
      ],
    );
  }
}

class _KalshiDetailBody extends StatelessWidget {
  final CbbGame game;
  final KalshiGameDetail? detail;
  final bool isLoading;
  final bool hasLoaded;
  final int selectedCategory;
  final ValueChanged<int> onSelectCategory;

  const _KalshiDetailBody({
    required this.game,
    required this.detail,
    required this.isLoading,
    required this.hasLoaded,
    required this.selectedCategory,
    required this.onSelectCategory,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading || !hasLoaded) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: CbbColors.emerald100)),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: CbbColors.emerald600,
              ),
            ),
            SizedBox(width: 8),
            Text(
              'Loading from Kalshi…',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: CbbColors.slate500,
              ),
            ),
          ],
        ),
      );
    }

    if (detail == null) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: CbbColors.emerald100)),
        ),
        child: const Text(
          'Couldn\'t load Kalshi details.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: CbbColors.slate500),
        ),
      );
    }

    final safeIdx = detail!.props.isEmpty
        ? 0
        : selectedCategory.clamp(0, detail!.props.length - 1);
    final activeCategory =
        detail!.props.isNotEmpty ? detail!.props[safeIdx] : null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.75),
        border: const Border(top: BorderSide(color: CbbColors.emerald100)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _KalshiPriceChart(game: game, detail: detail!),
          if (activeCategory != null) ...[
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < detail!.props.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(detail!.props[i].category),
                        selected: i == safeIdx,
                        onSelected: (_) => onSelectCategory(i),
                        selectedColor: CbbColors.emerald700,
                        backgroundColor: Colors.white,
                        labelStyle: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: i == safeIdx
                              ? Colors.white
                              : CbbColors.slate600,
                        ),
                        shape: const StadiumBorder(
                          side: BorderSide(color: CbbColors.slate200),
                        ),
                        showCheckmark: false,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 260),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: CbbColors.slate200),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: activeCategory.players.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, color: CbbColors.slate100),
                itemBuilder: (context, idx) {
                  final p = activeCategory.players[idx];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: CbbColors.slate900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: p.lines
                              .map(
                                (line) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: CbbColors.slate100,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text.rich(
                                    TextSpan(
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: CbbColors.slate700,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                      children: [
                                        TextSpan(text: '${line.label} '),
                                        TextSpan(
                                          text: formatKalshiPct(line.prob),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: CbbColors.slate900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _KalshiPriceChart extends StatelessWidget {
  final CbbGame game;
  final KalshiGameDetail detail;

  const _KalshiPriceChart({required this.game, required this.detail});

  @override
  Widget build(BuildContext context) {
    final points = [...detail.history, ...detail.live];
    if (points.length < 2) {
      return const Text(
        'Not enough trading yet to chart the price.',
        style: TextStyle(fontSize: 12, color: CbbColors.slate500),
      );
    }

    final probs = points.map((p) => p.prob).toList();
    final minP = probs.reduce(math.min);
    final maxP = probs.reduce(math.max);
    final mid = (minP + maxP) / 2;
    final half = math.max(0.1, (maxP - minP) / 2 + 0.03);
    final lo = math.max(0.0, math.min(mid - half, 1.0 - 2 * half));
    final hi = math.min(1.0, lo + 2 * half);

    final home = cbbTeamName(game, CbbSide.home);
    final away = cbbTeamName(game, CbbSide.away);
    final first = points.first.prob;
    final last = points.last.prob;
    final t0 = points.first.x;
    final t1 = points.last.x;
    final hasTipoffLine =
        detail.tipoff >= t0 && detail.tipoff <= t1 && detail.live.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: const TextStyle(
                    fontSize: 11,
                    color: CbbColors.slate500,
                  ),
                  children: [
                    TextSpan(
                      text: home,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: CbbColors.slate900,
                      ),
                    ),
                    const TextSpan(text: ' win chance on Kalshi'),
                  ],
                ),
              ),
            ),
            Text.rich(
              TextSpan(
                style: const TextStyle(
                  fontSize: 11,
                  color: CbbColors.slate500,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                children: [
                  TextSpan(text: '${formatKalshiPct(first)} → '),
                  TextSpan(
                    text: formatKalshiPct(last),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: CbbColors.slate900,
                    ),
                  ),
                  TextSpan(text: ' ($away ${formatKalshiPct(1 - last)})'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 88,
          child: CustomPaint(
            painter: _PriceSparklinePainter(
              points: points,
              lo: lo,
              hi: hi,
              tipoff: detail.tipoff.toDouble(),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 2,
          children: [
            Text(
              detail.history.isNotEmpty ? 'Before tip-off (hourly)' : 'Tip-off',
              style: const TextStyle(fontSize: 10, color: CbbColors.slate400),
            ),
            if (hasTipoffLine)
              const Text(
                'Tip-off · in-game by the minute',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: CbbColors.pink,
                ),
              ),
            Text(
              '${formatKalshiPct(lo)}–${formatKalshiPct(hi)} scale${lo < 0.5 && hi > 0.5 ? ' · 50% dashed' : ''}',
              style: const TextStyle(
                fontSize: 10,
                color: CbbColors.slate400,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _PriceSparklinePainter extends CustomPainter {
  final List<KalshiPoint> points;
  final double lo;
  final double hi;
  final double tipoff;

  _PriceSparklinePainter({
    required this.points,
    required this.lo,
    required this.hi,
    required this.tipoff,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final t0 = points.first.x;
    final t1 = points.last.x;
    final dt = math.max(1.0, t1 - t0);
    final dp = math.max(0.01, hi - lo);

    double xOf(double t) => ((t - t0) / dt) * size.width;
    double yOf(double p) => size.height - ((p - lo) / dp) * size.height;

    // 50% dashed reference line
    if (lo < 0.5 && hi > 0.5) {
      final yHalf = yOf(0.5);
      final paint = Paint()
        ..color = CbbColors.slate300
        ..strokeWidth = 1;
      for (double x = 0; x < size.width; x += 6) {
        canvas.drawLine(
          Offset(x, yHalf),
          Offset(math.min(x + 3, size.width), yHalf),
          paint,
        );
      }
    }

    // Tip-off vertical dashed line
    if (tipoff >= t0 && tipoff <= t1) {
      final xTip = xOf(tipoff);
      final paint = Paint()
        ..color = CbbColors.pink
        ..strokeWidth = 1.2;
      for (double y = 0; y < size.height; y += 5) {
        canvas.drawLine(
          Offset(xTip, y),
          Offset(xTip, math.min(y + 2.5, size.height)),
          paint,
        );
      }
    }

    // Probability path
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final px = xOf(points[i].x);
      final py = yOf(points[i].prob);
      if (i == 0) {
        path.moveTo(px, py);
      } else {
        path.lineTo(px, py);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = CbbColors.emerald700
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _PriceSparklinePainter old) {
    return old.points != points ||
        old.lo != lo ||
        old.hi != hi ||
        old.tipoff != tipoff;
  }
}

class CbbKalshiScorecard extends StatelessWidget {
  final List<FinishedBoardGame> games;
  final Map<String, KalshiGame> kalshiGames;

  const CbbKalshiScorecard({
    super.key,
    required this.games,
    required this.kalshiGames,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <({
      FinishedBoardGame entry,
      KalshiGame kalshi,
      CbbSide winner,
    })>[];

    for (final entry in games) {
      final k = kalshiGames[entry.game.id];
      final winner = _winnerOf(k, entry.live);
      if (k?.pregame != null && winner != null) {
        rows.add((entry: entry, kalshi: k!, winner: winner));
      }
    }

    if (rows.isEmpty) return const SizedBox.shrink();

    ({int right, int of}) tally(bool? Function(int i) check) {
      var right = 0;
      var of = 0;
      for (var i = 0; i < rows.length; i++) {
        final v = check(i);
        if (v != null) {
          of++;
          if (v) right++;
        }
      }
      return (right: right, of: of);
    }

    final kalshiScore =
        tally((i) => rows[i].kalshi.pregame!.probFor(rows[i].winner) > 0.5);
    final booksScore = tally((i) {
      final fair = rows[i].entry.game.fairWinProb;
      return fair != null ? fair.forSide(rows[i].winner) > 0.5 : null;
    });
    final modelScore = tally((i) {
      final pred = rows[i].entry.prediction;
      return pred != null ? pred.pick == rows[i].winner : null;
    });

    final scores = [
      (label: 'Kalshi', score: kalshiScore),
      (label: 'Sportsbooks', score: booksScore),
      (label: 'Our model', score: modelScore),
    ];
    final best = scores
        .map((s) => s.score.of > 0 ? s.score.right / s.score.of : 0.0)
        .reduce(math.max);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: CbbColors.emerald50.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _emeraldBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'WHO CALLED THE WINNERS · ${rows.length} FINISHED ${rows.length == 1 ? 'GAME' : 'GAMES'} ON KALSHI',
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: CbbColors.emerald700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < scores.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: CbbColors.emerald100),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          scores[i].label,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: CbbColors.slate500,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${scores[i].score.right}/${scores[i].score.of}',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: scores[i].score.of > 0 &&
                                    scores[i].score.right / scores[i].score.of ==
                                        best
                                ? CbbColors.emerald700
                                : CbbColors.slate900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'A call is the side each one made the favourite: Kalshi in the hour before tip-off, the sportsbooks\' pre-game odds, and our model\'s pick.',
            style: TextStyle(fontSize: 10.5, color: CbbColors.slate500),
          ),
        ],
      ),
    );
  }
}
