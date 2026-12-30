/// Kalshi Tennis board displaying every open or recently finished Kalshi
/// tennis match (all tours) and tournament-winner futures markets.
///
/// Mirrors `web/src/components/odds/KalshiTennisBoard.tsx`.
library;

import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../models/kalshi.dart';
import '../../providers/college_basketball_provider.dart';
import 'cbb_shared_widgets.dart';

enum _KalshiTennisTab { matches, futures }

class KalshiTennisView extends StatefulWidget {
  final CollegeBasketballProvider provider;

  const KalshiTennisView({super.key, required this.provider});

  @override
  State<KalshiTennisView> createState() => _KalshiTennisViewState();
}

class _KalshiTennisViewState extends State<KalshiTennisView> {
  _KalshiTennisTab _view = _KalshiTennisTab.matches;
  KalshiTennisMatchState _state = KalshiTennisMatchState.upcoming;
  String _tour = 'all';
  String _futuresTour = 'all';

  static const int _futuresShown = 8;

  String _formatPct(double? p) {
    if (p == null) return '–';
    if (p < 0.01) return '<1%';
    return '${(p * 100).round()}%';
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final board = provider.kalshiTennisBoard;

    if (board == null && provider.isLoadingKalshiTennis) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 64),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: CbbColors.pink),
            SizedBox(height: 12),
            Text(
              'Loading Kalshi tennis…',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: CbbColors.slate600,
              ),
            ),
          ],
        ),
      );
    }

    if (board == null) {
      return CbbCard(
        padding: const EdgeInsets.all(24),
        child: Text(
          provider.kalshiTennisError ??
              "Couldn't reach Kalshi. Retrying every minute.",
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: CbbColors.slate600,
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top toggle: Matches | Tournament winners
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: CbbColors.slate200),
          ),
          child: Row(
            children: [
              Expanded(
                child: _TopViewButton(
                  label: 'Matches',
                  selected: _view == _KalshiTennisTab.matches,
                  onTap: () => setState(() => _view = _KalshiTennisTab.matches),
                ),
              ),
              Expanded(
                child: _TopViewButton(
                  label: 'Tournament winners',
                  selected: _view == _KalshiTennisTab.futures,
                  onTap: () => setState(() => _view = _KalshiTennisTab.futures),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(top: 5),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: CbbColors.emerald600,
              ),
            ),
            const SizedBox(width: 7),
            const Expanded(
              child: Text(
                'Live prices from Kalshi, every ATP, WTA, Challenger and ITF match it lists · refreshes every minute',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: CbbColors.slate500,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_view == _KalshiTennisTab.matches)
          _buildMatchesView(board)
        else
          _buildFuturesView(board),
        const SizedBox(height: 18),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.access_time_rounded,
                size: 14,
                color: CbbColors.slate500,
              ),
            ),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                'Prices are Kalshi\'s live bid/ask midpoint: the cost of a contract that pays \$1 if it happens, i.e. the market\'s probability. Ranks are from the ESPN ATP / WTA top 150. Estimates only, not betting advice. Please bet responsibly.',
                style: TextStyle(
                  fontSize: 11,
                  color: CbbColors.slate500,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMatchesView(KalshiTennisBoard board) {
    final counts = <KalshiTennisMatchState, int>{
      KalshiTennisMatchState.upcoming: 0,
      KalshiTennisMatchState.live: 0,
      KalshiTennisMatchState.finalState: 0,
    };
    for (final t in board.tours) {
      for (final m in t.matches) {
        counts[m.state] = (counts[m.state] ?? 0) + 1;
      }
    }

    final toursInState = board.tours
        .map(
          (t) => KalshiTennisTour(
            key: t.key,
            label: t.label,
            matches: t.matches.where((m) => m.state == _state).toList(),
          ),
        )
        .where((t) => t.matches.isNotEmpty)
        .toList();

    final shownTour = toursInState.any((t) => t.key == _tour) ? _tour : 'all';

    final matches = <({KalshiTennisMatch match, String tourLabel})>[
      for (final t in toursInState)
        if (shownTour == 'all' || t.key == shownTour)
          for (final m in t.matches) (match: m, tourLabel: t.label),
    ];

    matches.sort((a, b) => _state == KalshiTennisMatchState.finalState
        ? b.match.start.compareTo(a.match.start)
        : a.match.start.compareTo(b.match.start));

    final groups = <({
      String name,
      List<({KalshiTennisMatch match, String tourLabel})> matches,
    })>[];
    for (final item in matches) {
      final tournament = item.match.tournament.isNotEmpty
          ? item.match.tournament
          : 'Tennis';
      final name = '${item.tourLabel} · $tournament';
      final idx = groups.indexWhere((g) => g.name == name);
      if (idx >= 0) {
        groups[idx].matches.add(item);
      } else {
        groups.add((name: name, matches: [item]));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Status sub-tabs: Upcoming | Live | Finished
        Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: CbbColors.slate200)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: KalshiTennisMatchState.values.map((st) {
                final selected = st == _state;
                final count = counts[st] ?? 0;
                return InkWell(
                  onTap: () => setState(() => _state = st),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                    margin: const EdgeInsets.only(right: 20),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: selected ? CbbColors.pink : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Text.rich(
                      TextSpan(
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: selected
                              ? CbbColors.slate900
                              : CbbColors.slate500,
                        ),
                        children: [
                          TextSpan(text: st.label),
                          TextSpan(
                            text: ' $count',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: selected
                                  ? CbbColors.slate500
                                  : CbbColors.slate400,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
        if (toursInState.length > 1) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterChipPill(
                  label:
                      'All tours ${toursInState.fold<int>(0, (n, t) => n + t.matches.length)}',
                  selected: shownTour == 'all',
                  onTap: () => setState(() => _tour = 'all'),
                ),
                for (final t in toursInState) ...[
                  const SizedBox(width: 8),
                  _FilterChipPill(
                    label: '${t.label} ${t.matches.length}',
                    selected: shownTour == t.key,
                    onTap: () => setState(() => _tour = t.key),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (groups.isEmpty)
          CbbCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  'No ${_state == KalshiTennisMatchState.finalState ? 'finished' : _state.slug} tennis matches on Kalshi right now.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: CbbColors.slate700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _state == KalshiTennisMatchState.live
                      ? 'Matches move here once they start.'
                      : _state == KalshiTennisMatchState.finalState
                          ? 'Results from the last three days show here.'
                          : 'ATP and WTA match markets open as the new season starts in early January; the Australian Open begins 17 January.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: CbbColors.slate500,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          )
        else
          for (var gi = 0; gi < groups.length; gi++) ...[
            if (gi > 0) const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text.rich(
                TextSpan(
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: CbbColors.slate500,
                  ),
                  children: [
                    TextSpan(text: groups[gi].name.toUpperCase()),
                    TextSpan(
                      text: ' · ${groups[gi].matches.length}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: CbbColors.slate400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            for (var mi = 0; mi < groups[gi].matches.length; mi++) ...[
              if (mi > 0) const SizedBox(height: 10),
              _TennisMatchCard(
                match: groups[gi].matches[mi].match,
                formatPct: _formatPct,
              ),
            ],
          ],
      ],
    );
  }

  Widget _buildFuturesView(KalshiTennisBoard board) {
    final futures = board.futures
        .where((f) => _futuresTour == 'all' || f.tour == _futuresTour)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _FilterChipPill(
              label: 'All',
              selected: _futuresTour == 'all',
              onTap: () => setState(() => _futuresTour = 'all'),
            ),
            const SizedBox(width: 8),
            _FilterChipPill(
              label: 'ATP',
              selected: _futuresTour == 'atp',
              onTap: () => setState(() => _futuresTour = 'atp'),
            ),
            const SizedBox(width: 8),
            _FilterChipPill(
              label: 'WTA',
              selected: _futuresTour == 'wta',
              onTap: () => setState(() => _futuresTour = 'wta'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (futures.isEmpty)
          const CbbCard(
            padding: EdgeInsets.all(24),
            child: Text(
              'No tournament-winner markets open on Kalshi right now.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: CbbColors.slate600),
            ),
          )
        else
          for (var i = 0; i < futures.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _FuturesCard(
              market: futures[i],
              initialShown: _futuresShown,
              formatPct: _formatPct,
            ),
          ],
      ],
    );
  }
}

class _TopViewButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TopViewButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? CbbColors.slate900 : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.bold,
            color: selected ? Colors.white : CbbColors.slate600,
          ),
        ),
      ),
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? CbbColors.slate900 : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? Colors.transparent : CbbColors.slate200,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: selected ? Colors.white : CbbColors.slate600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _TennisMatchCard extends StatelessWidget {
  final KalshiTennisMatch match;
  final String Function(double?) formatPct;

  const _TennisMatchCard({
    required this.match,
    required this.formatPct,
  });

  @override
  Widget build(BuildContext context) {
    final isFinal = match.state == KalshiTennisMatchState.finalState;
    final isLive = match.state == KalshiTennisMatchState.live;

    return CbbCard(
      isLive: isLive,
      borderRadius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.access_time_rounded,
                size: 13.5,
                color: CbbColors.slate500,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      formatTipoff(match.start),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: CbbColors.slate500,
                      ),
                    ),
                    if (isLive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: CbbColors.pink,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'LIVE',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      )
                    else if (isFinal)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: CbbColors.slate900,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'FINAL',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (match.url.isNotEmpty)
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: match.url));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Kalshi link copied to clipboard'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  child: const Text(
                    'Kalshi ↗',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: CbbColors.emerald700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (var i = 0; i < match.players.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: CbbColors.slate100),
            _PlayerRow(
              player: match.players[i],
              isFinal: isFinal,
              isWinner: isFinal && match.winner == i,
              lost: isFinal && match.winner != i,
              formatPct: formatPct,
            ),
          ],
        ],
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  final KalshiTennisPlayer player;
  final bool isFinal;
  final bool isWinner;
  final bool lost;
  final String Function(double?) formatPct;

  const _PlayerRow({
    required this.player,
    required this.isFinal,
    required this.isWinner,
    required this.lost,
    required this.formatPct,
  });

  @override
  Widget build(BuildContext context) {
    final ptsFormat = NumberFormat.decimalPattern();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (player.flag != null && player.flag!.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: CachedNetworkImage(
                imageUrl: player.flag!,
                width: 22,
                height: 15,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => const SizedBox(width: 22),
              ),
            )
          else
            const SizedBox(width: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        player.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color:
                              lost ? CbbColors.slate400 : CbbColors.slate900,
                        ),
                      ),
                    ),
                    if (isWinner) ...[
                      const SizedBox(width: 5),
                      const Icon(
                        Icons.check_rounded,
                        size: 15,
                        color: CbbColors.emerald600,
                      ),
                    ],
                  ],
                ),
                if (player.rank != null)
                  Text(
                    '#${player.rank}'
                    '${player.points != null ? ' · ${ptsFormat.format(player.points)} pts' : ''}'
                    '${player.country != null ? ' · ${player.country}' : ''}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: CbbColors.slate400,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isFinal)
            Text(
              lost ? 'Lost' : 'Won',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: lost ? CbbColors.slate400 : CbbColors.emerald700,
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatPct(player.prob),
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: CbbColors.slate900,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                if (player.ask != null)
                  Text(
                    'Yes ${(player.ask! * 100).round()}¢',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: CbbColors.slate400,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _FuturesCard extends StatefulWidget {
  final KalshiTennisFuture market;
  final int initialShown;
  final String Function(double?) formatPct;

  const _FuturesCard({
    required this.market,
    required this.initialShown,
    required this.formatPct,
  });

  @override
  State<_FuturesCard> createState() => _FuturesCardState();
}

class _FuturesCardState extends State<_FuturesCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.market;
    final shown =
        _all ? m.players : m.players.take(widget.initialShown).toList();
    final top = m.players.isNotEmpty && m.players.first.prob > 0
        ? m.players.first.prob
        : 1.0;

    String? settlesText;
    if (m.close != null) {
      final parsed = DateTime.tryParse(m.close!);
      if (parsed != null) {
        settlesText =
            'Settles ${DateFormat('d MMM y').format(parsed.toLocal())}';
      }
    }

    return CbbCard(
      borderRadius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: CbbColors.slate900,
                      ),
                    ),
                    if (settlesText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        settlesText,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: CbbColors.slate400,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (m.url.isNotEmpty)
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: m.url));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Kalshi link copied to clipboard'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                  child: const Text(
                    'Kalshi ↗',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: CbbColors.emerald700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            Row(
              children: [
                SizedBox(
                  width: 132,
                  child: Text(
                    shown[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: CbbColors.slate700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: CbbColors.slate100,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor:
                          math.max(0.02, (shown[i].prob / top).clamp(0.0, 1.0)),
                      child: Container(
                        decoration: BoxDecoration(
                          color: CbbColors.emerald600,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 38,
                  child: Text(
                    widget.formatPct(shown[i].prob),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: CbbColors.slate900,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (m.players.length > widget.initialShown) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _all = !_all),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  _all ? 'Show top ${widget.initialShown}' : 'Show all ${m.players.length}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: CbbColors.pink,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
