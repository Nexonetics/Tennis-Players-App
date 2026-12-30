/// Game card displaying tip-off / live score status, consensus spread, best
/// moneyline, record-vs-odds mismatch banner, and expandable prediction,
/// analysis, and sportsbook comparison panels.
///
/// Mirrors `GameCard` in `web/src/app/college-basketball/page.tsx`.
library;

import 'package:flutter/material.dart';
import '../../domain/cbb_model.dart';
import '../../models/college_basketball.dart';
import '../../models/kalshi.dart';
import '../../services/cbb_live_scores_service.dart';
import 'cbb_books_table.dart';
import 'cbb_kalshi_panel.dart';
import 'cbb_prediction_panel.dart';
import 'cbb_shared_widgets.dart';

class CbbGameCard extends StatefulWidget {
  final CbbGame game;
  final CbbGamePrediction? prediction;
  final bool started;
  final CbbLiveScore? live;
  final bool highlighted;
  final bool isPlayers;
  final KalshiGame? kalshiGame;
  final KalshiGameDetail? kalshiDetail;
  final bool isKalshiDetailLoading;
  final bool hasKalshiDetailLoaded;
  final VoidCallback? onLoadKalshiDetail;

  const CbbGameCard({
    super.key,
    required this.game,
    required this.prediction,
    required this.started,
    this.live,
    this.highlighted = false,
    this.isPlayers = false,
    this.kalshiGame,
    this.kalshiDetail,
    this.isKalshiDetailLoading = false,
    this.hasKalshiDetailLoaded = false,
    this.onLoadKalshiDetail,
  });

  @override
  State<CbbGameCard> createState() => _CbbGameCardState();
}

class _CbbGameCardState extends State<CbbGameCard> {
  bool _showPrediction = false;
  bool _showAnalysis = false;
  bool _showBooks = false;

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    final prediction = widget.prediction;
    final live = widget.live;
    final mismatch = findRecordOddsMismatch(game);
    final upset = findUpset(prediction, live);
    final scored =
        live != null && live.state != CbbLiveState.off ? live : null;
    final isLive = live?.state == CbbLiveState.live;
    final linesMuted = widget.started || live != null;

    return CbbCard(
      isLive: isLive,
      borderColor: widget.highlighted ? CbbColors.pink : null,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row: tipoff time + status + O/U pill
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 14,
                          color: CbbColors.slate500,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            formatTipoff(game.commenceTime),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: CbbColors.slate500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (live != null)
                      _LiveStatusBadge(live: live)
                    else if (widget.started)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: CbbColors.amber50,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'STARTED · PRE-GAME LINES',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.4,
                            color: CbbColors.amber700,
                          ),
                        ),
                      ),
                    if (upset != null) _UpsetBadge(game: game, upset: upset),
                  ],
                ),
              ),
              if (game.consensusTotal != null) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: linesMuted
                      ? 'Pre-game total'
                      : 'Consensus over/under total',
                  child: Container(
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
                      'O/U ${formatNumberCompact(game.consensusTotal!)}',
                      semanticsLabel:
                          '${linesMuted ? 'Pre-game over under' : 'Over under'} ${formatNumberCompact(game.consensusTotal!)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: linesMuted
                            ? CbbColors.slate500
                            : CbbColors.slate700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),

          // Team grid
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 460;
              final scoreW = compact ? 38.0 : 54.0;
              final spreadW = compact ? 52.0 : 72.0;
              final mlW = compact ? 68.0 : 98.0;

              return Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.isPlayers ? 'PLAYER' : 'TEAM',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: CbbColors.slate500,
                          ),
                        ),
                      ),
                      if (scored != null)
                        SizedBox(
                          width: scoreW,
                          child: const Text(
                            'SCORE',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                              color: CbbColors.slate500,
                            ),
                          ),
                        ),
                      SizedBox(
                        width: spreadW,
                        child: const Text(
                          'SPREAD',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: CbbColors.slate500,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: mlW,
                        child: const Text(
                          'BEST ML',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: CbbColors.slate500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _TeamRow(
                    side: game.away,
                    venue: CbbSide.away,
                    spread: game.consensusSpread?.away,
                    moneyline: game.bestMoneyline.away,
                    mismatch: mismatch != null,
                    isPlayers: widget.isPlayers,
                    live: scored,
                    muted: linesMuted,
                    compact: compact,
                    scoreWidth: scoreW,
                    spreadWidth: spreadW,
                    mlWidth: mlW,
                  ),
                  const Divider(height: 1, color: CbbColors.slate100),
                  _TeamRow(
                    side: game.home,
                    venue: CbbSide.home,
                    spread: game.consensusSpread?.home,
                    moneyline: game.bestMoneyline.home,
                    mismatch: mismatch != null,
                    isPlayers: widget.isPlayers,
                    live: scored,
                    muted: linesMuted,
                    compact: compact,
                    scoreWidth: scoreW,
                    spreadWidth: spreadW,
                    mlWidth: mlW,
                  ),
                ],
              );
            },
          ),

          // Mismatch warning
          if (mismatch != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: CbbColors.red50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: CbbColors.red100),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.warning_amber_rounded,
                      size: 15,
                      color: CbbColors.red700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _mismatchText(game, mismatch),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: CbbColors.red700,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (widget.kalshiGame != null)
            CbbKalshiMarketSection(
              game: game,
              kalshi: widget.kalshiGame!,
              prediction: prediction,
              live: live,
              started: widget.started,
              detail: widget.kalshiDetail,
              isDetailLoading: widget.isKalshiDetailLoading,
              hasDetailLoaded: widget.hasKalshiDetailLoaded,
              onLoadDetail: widget.onLoadKalshiDetail ?? () {},
            ),

          // Expandable section buttons
          if (prediction != null || game.books.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                if (prediction != null)
                  _ExpandToggleButton(
                    label: _showPrediction ? 'Show less' : 'Show more',
                    expanded: _showPrediction,
                    onTap: () =>
                        setState(() => _showPrediction = !_showPrediction),
                  ),
                if (prediction != null && prediction.factors.isNotEmpty)
                  _ExpandToggleButton(
                    label: _showAnalysis
                        ? 'Hide win–loss analysis'
                        : 'Show win–loss analysis',
                    expanded: _showAnalysis,
                    onTap: () => setState(() => _showAnalysis = !_showAnalysis),
                  ),
                if (game.books.isNotEmpty)
                  _ExpandToggleButton(
                    label:
                        '${_showBooks ? 'Hide' : 'Compare'} ${game.books.length} sportsbooks',
                    expanded: _showBooks,
                    onTap: () => setState(() => _showBooks = !_showBooks),
                  ),
              ],
            ),
          ],

          if (_showPrediction && prediction != null) ...[
            const SizedBox(height: 10),
            CbbPredictionPanel(
              game: game,
              prediction: prediction,
              started: widget.started,
            ),
          ],
          if (_showAnalysis && prediction != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: CbbColors.slate100),
            const SizedBox(height: 12),
            CbbAnalysisTable(game: game, prediction: prediction),
          ],
          if (_showBooks) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: CbbColors.slate100),
            const SizedBox(height: 12),
            CbbBooksTable(game: game, muted: linesMuted),
          ],
        ],
      ),
    );
  }

  String _mismatchText(CbbGame game, CbbRecordOddsMismatch m) {
    final dog = cbbTeamName(game, m.side);
    final favSide = otherSide(m.side);
    final fav = cbbTeamName(game, favSide);
    if (m.kind == CbbMismatchKind.rank &&
        m.homeRank != null &&
        m.awayRank != null) {
      return 'Mismatch: $dog is ranked higher (#${m.rankFor(m.side)}) but is the underdog (${formatOdds(m.priceFor(m.side))}); $fav is ranked lower (#${m.rankFor(favSide)}) but is the favourite (${formatOdds(m.priceFor(favSide))}).';
    }
    final dogPct = '${(m.winPctFor(m.side) * 100).round()}%';
    final favPct = '${(m.winPctFor(favSide) * 100).round()}%';
    return 'Mismatch: $dog has the better record ($dogPct) but is the underdog (${formatOdds(m.priceFor(m.side))}); $fav has the worse record ($favPct) but is the favourite (${formatOdds(m.priceFor(favSide))}).';
  }
}

class _UpsetBadge extends StatelessWidget {
  final CbbGame game;
  final CbbUpset upset;

  const _UpsetBadge({required this.game, required this.upset});

  @override
  Widget build(BuildContext context) {
    final dog = cbbTeamName(game, upset.underdog);
    final label = upset.kind == CbbUpsetKind.finalState
        ? 'UPSET · $dog BEAT THE FAVORITE'
        : 'UPSET ALERT · $dog LEADS';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: CbbColors.amber100,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.4,
          color: CbbColors.amber700,
        ),
      ),
    );
  }
}

class _TeamRow extends StatelessWidget {
  final CbbGameSide side;
  final CbbSide venue;
  final double? spread;
  final CbbPriceQuote? moneyline;
  final bool mismatch;
  final bool isPlayers;
  final CbbLiveScore? live;
  final bool muted;
  final bool compact;
  final double scoreWidth;
  final double spreadWidth;
  final double mlWidth;

  const _TeamRow({
    required this.side,
    required this.venue,
    required this.spread,
    required this.moneyline,
    required this.mismatch,
    this.isPlayers = false,
    required this.live,
    this.muted = false,
    required this.compact,
    required this.scoreWidth,
    required this.spreadWidth,
    required this.mlWidth,
  });

  @override
  Widget build(BuildContext context) {
    final name = side.displayName;
    final score = live?.scoreFor(venue);
    final showCompactTagOnSecondLine = compact && live != null;
    final showMismatchInMetadata = compact && mismatch;
    final tag = isPlayers
        ? (side.rank != null ? '#${side.rank}' : null)
        : side.record;

    return Container(
      padding: EdgeInsets.symmetric(
        vertical: 10,
        horizontal: mismatch ? 8 : 0,
      ),
      decoration: mismatch
          ? BoxDecoration(
              color: CbbColors.red50,
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                CbbTeamLogo(src: side.logo, name: name, size: 36),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: CbbColors.slate900,
                              ),
                            ),
                          ),
                          if (tag != null && !showCompactTagOnSecondLine) ...[
                            const SizedBox(width: 5),
                            Text(
                              '($tag)',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: CbbColors.slate500,
                              ),
                            ),
                          ],
                          if (mismatch && !showMismatchInMetadata) ...[
                            const SizedBox(width: 6),
                            const _MismatchBadge(),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      if (isPlayers)
                        side.teamId != null
                            ? Wrap(
                                spacing: 6,
                                runSpacing: 3,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (showMismatchInMetadata)
                                    const _MismatchBadge(),
                                  if (showCompactTagOnSecondLine && tag != null)
                                    Text(
                                      tag,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                        color: CbbColors.slate600,
                                      ),
                                    ),
                                  if (side.points != null)
                                    Text(
                                      '${side.points!.round()} pts',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: CbbColors.slate500,
                                      ),
                                    ),
                                  if (side.conference != null &&
                                      side.conference!.isNotEmpty)
                                    Text(
                                      '• ${side.conference}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: CbbColors.slate500,
                                      ),
                                    ),
                                ],
                              )
                            : const Text(
                                'Unranked (outside the top 150)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: CbbColors.slate500,
                                ),
                              )
                      else if (side.teamId != null)
                        Wrap(
                          spacing: 6,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (showMismatchInMetadata) const _MismatchBadge(),
                            if (showCompactTagOnSecondLine &&
                                side.record != null)
                              Text(
                                side.record!,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: CbbColors.slate600,
                                ),
                              ),
                            Text(
                              '${venue == CbbSide.home ? 'Home' : 'Away'} ${side.venueRecord ?? '—'}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: CbbColors.slate500,
                              ),
                            ),
                            if (!compact &&
                                side.conference != null &&
                                side.conference!.isNotEmpty)
                              Text(
                                '• ${side.conference}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: CbbColors.slate500,
                                ),
                              ),
                            CbbStreakBadge(streak: side.streak),
                          ],
                        )
                      else
                        Text(
                          'No record found for “${side.name}”',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: CbbColors.amber700,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (live != null)
            SizedBox(
              width: scoreWidth,
              child: Center(
                child: _ScoreCell(
                  score: score,
                  color: _scoreColor(live!, venue),
                  flash: live!.changed,
                  statusLabel: _scoreStatusLabel(live!, venue),
                ),
              ),
            ),
          SizedBox(
            width: spreadWidth,
            child: _wrapMutedTooltip(
              'Pre-game spread',
              Text(
                formatSpread(spread),
                textAlign: TextAlign.center,
                semanticsLabel: muted
                    ? '${formatSpread(spread)}, pre-game spread'
                    : null,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: muted ? CbbColors.slate500 : CbbColors.slate900,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          SizedBox(
            width: mlWidth,
            child: _wrapMutedTooltip(
              'Pre-game moneyline',
              Column(
                children: [
                  Text(
                    formatOdds(moneyline?.price),
                    textAlign: TextAlign.center,
                    semanticsLabel: muted
                        ? '${formatOdds(moneyline?.price)}, pre-game moneyline'
                        : null,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: muted ? CbbColors.slate500 : CbbColors.slate900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (moneyline != null)
                    Text(
                      moneyline!.book,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: CbbColors.slate500,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _wrapMutedTooltip(String message, Widget child) =>
      muted ? Tooltip(message: message, child: child) : child;

  String? _scoreStatusLabel(CbbLiveScore liveScore, CbbSide side) {
    if (liveScore.state == CbbLiveState.finalState) {
      if (liveScore.winner == side) return 'winner';
      return null;
    }
    final mine = liveScore.scoreFor(side) ?? 0;
    final theirs = liveScore.scoreFor(otherSide(side)) ?? 0;
    return mine > theirs ? 'leading' : null;
  }

  Color _scoreColor(CbbLiveScore score, CbbSide side) {
    if (score.state == CbbLiveState.finalState) {
      if (score.winner == null) return CbbColors.slate900;
      return score.winner == side ? CbbColors.slate900 : CbbColors.slate500;
    }
    final mine = score.scoreFor(side) ?? 0;
    final theirs = score.scoreFor(otherSide(side)) ?? 0;
    return mine > theirs ? CbbColors.pink : CbbColors.slate900;
  }
}

class _ScoreCell extends StatelessWidget {
  final int? score;
  final Color color;
  final bool flash;
  final String? statusLabel;

  const _ScoreCell({
    required this.score,
    required this.color,
    required this.flash,
    this.statusLabel,
  });

  @override
  Widget build(BuildContext context) {
    final scoreText = score?.toString() ?? '–';
    final text = Text(
      scoreText,
      semanticsLabel:
          statusLabel != null && score != null ? '$scoreText, $statusLabel' : null,
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );

    if (!flash || MediaQuery.disableAnimationsOf(context)) return text;

    return TweenAnimationBuilder<double>(
      key: ValueKey('flash-$score'),
      tween: Tween(begin: 1.0, end: 0.0),
      duration: const Duration(milliseconds: 1400),
      builder: (context, t, child) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            boxShadow: [
              BoxShadow(
                color: CbbColors.pink.withValues(alpha: 0.45 * t),
                blurRadius: 6 * t,
                spreadRadius: 2 * t,
              ),
            ],
          ),
          child: child,
        );
      },
      child: text,
    );
  }
}

class _LiveStatusBadge extends StatefulWidget {
  final CbbLiveScore live;

  const _LiveStatusBadge({required this.live});

  @override
  State<_LiveStatusBadge> createState() => _LiveStatusBadgeState();
}

class _LiveStatusBadgeState extends State<_LiveStatusBadge>
    with SingleTickerProviderStateMixin {
  AnimationController? _pulse;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _LiveStatusBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.live.state != widget.live.state) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (widget.live.state == CbbLiveState.live && !reduceMotion) {
      _pulse ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1200),
      )..repeat(reverse: true);
    } else {
      _pulse?.dispose();
      _pulse = null;
    }
  }

  @override
  void dispose() {
    _pulse?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final live = widget.live;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (live.state == CbbLiveState.live) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: CbbColors.pink,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FadeTransition(
                  opacity: _pulse ?? const AlwaysStoppedAnimation(1.0),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const Text(
                  'LIVE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          if (live.status.isNotEmpty)
            Text(
              live.status,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: CbbColors.pink,
              ),
            ),
        ] else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: live.state == CbbLiveState.finalState
                  ? CbbColors.slate900
                  : CbbColors.slate100,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              (live.status.isNotEmpty
                      ? live.status
                      : (live.state == CbbLiveState.finalState
                          ? 'Final'
                          : 'Not played'))
                  .toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
                color: live.state == CbbLiveState.finalState
                    ? Colors.white
                    : CbbColors.slate600,
              ),
            ),
          ),
        const Text(
          'PRE-GAME LINES',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            color: CbbColors.slate500,
          ),
        ),
      ],
    );
  }
}

class _ExpandToggleButton extends StatelessWidget {
  final String label;
  final bool expanded;
  final VoidCallback onTap;

  const _ExpandToggleButton({
    required this.label,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      expanded: expanded,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: CbbColors.pink,
                  ),
                ),
                const SizedBox(width: 2),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0.0,
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: CbbColors.pink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MismatchBadge extends StatelessWidget {
  const _MismatchBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: CbbColors.red600,
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'MISMATCH',
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
          color: Colors.white,
        ),
      ),
    );
  }
}
