/// Multi-sportsbook odds comparison table with sticky sportsbook column.
///
/// Mirrors `BooksTable` in `web/src/app/college-basketball/page.tsx`.
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../domain/cbb_model.dart';
import '../../models/college_basketball.dart';
import 'cbb_shared_widgets.dart';

class CbbBooksTable extends StatelessWidget {
  final CbbGame game;
  final bool muted;

  const CbbBooksTable({
    super.key,
    required this.game,
    this.muted = false,
  });

  static const double _stickyColWidth = 116;
  static const double _headerHeight = 34;
  static const double _rowHeight = 40;

  String _mlSemanticLabel(double? price, double? best, double? worst) {
    final formatted = formatOdds(price);
    if (price == null || best == null || worst == null || best == worst) {
      return formatted;
    }
    if (price == best) return '$formatted, best price';
    if (price == worst) return '$formatted, worst price';
    return formatted;
  }

  @override
  Widget build(BuildContext context) {
    final awayPrices = game.books
        .map((b) => b.moneyline?.away)
        .whereType<double>()
        .toList();
    final homePrices = game.books
        .map((b) => b.moneyline?.home)
        .whereType<double>()
        .toList();

    final double? bestAway =
        awayPrices.isNotEmpty ? awayPrices.reduce(math.max) : null;
    final double? worstAway =
        awayPrices.isNotEmpty ? awayPrices.reduce(math.min) : null;
    final double? bestHome =
        homePrices.isNotEmpty ? homePrices.reduce(math.max) : null;
    final double? worstHome =
        homePrices.isNotEmpty ? homePrices.reduce(math.min) : null;

    final awayName = cbbTeamName(game, CbbSide.away);
    final homeName = cbbTeamName(game, CbbSide.home);

    TextStyle mlStyle(double? price, double? best, double? worst) {
      const base = TextStyle(
        fontSize: 12,
        color: CbbColors.slate700,
        fontFeatures: [FontFeature.tabularFigures()],
      );
      if (price == null || best == null || worst == null || best == worst) {
        return base;
      }
      if (price == best) {
        return base.copyWith(
          fontWeight: FontWeight.w800,
          color: CbbColors.emerald700,
        );
      }
      if (price == worst) {
        return base.copyWith(
          fontWeight: FontWeight.w600,
          color: CbbColors.rose600,
        );
      }
      return base;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MutedTableWrapper(
          muted: muted,
          child: LayoutBuilder(
          builder: (context, constraints) {
            const minRightWidth = 470.0;
            final availableRight =
                math.max(0.0, constraints.maxWidth - _stickyColWidth);
            final rightWidth = math.max(minRightWidth, availableRight);
            final scale = rightWidth / minRightWidth;

            final mlW = 74.0 * scale;
            final spreadW = 98.0 * scale;
            final totalW = 126.0 * scale;

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Sticky left Sportsbook column
                Container(
                  width: _stickyColWidth,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: CbbColors.slate900.withValues(alpha: 0.05),
                        blurRadius: 4,
                        offset: const Offset(3, 0),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: _headerHeight,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(right: 8),
                        child: const Text(
                          'SPORTSBOOK',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                            color: CbbColors.slate400,
                          ),
                        ),
                      ),
                      for (final b in game.books)
                        Container(
                          height: _rowHeight,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.only(right: 8),
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: CbbColors.slate100),
                            ),
                          ),
                          child: Text(
                            b.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: CbbColors.slate900,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // Scrollable prices area
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: rightWidth,
                      child: Column(
                        children: [
                          SizedBox(
                            height: _headerHeight,
                            child: Row(
                              children: [
                                _HeaderCell(
                                  text: '$awayName ML',
                                  width: mlW,
                                ),
                                _HeaderCell(
                                  text: '$homeName ML',
                                  width: mlW,
                                ),
                                _HeaderCell(
                                  text: '$awayName spread',
                                  width: spreadW,
                                ),
                                _HeaderCell(
                                  text: '$homeName spread',
                                  width: spreadW,
                                ),
                                _HeaderCell(
                                  text: 'Total (O / U)',
                                  width: totalW,
                                ),
                              ],
                            ),
                          ),
                          for (final b in game.books)
                            Container(
                              height: _rowHeight,
                              decoration: const BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: CbbColors.slate100),
                                ),
                              ),
                              child: Row(
                                children: [
                                  _DataCell(
                                    width: mlW,
                                    child: Text(
                                      formatOdds(b.moneyline?.away),
                                      semanticsLabel: _mlSemanticLabel(
                                        b.moneyline?.away,
                                        bestAway,
                                        worstAway,
                                      ),
                                      style: mlStyle(
                                        b.moneyline?.away,
                                        bestAway,
                                        worstAway,
                                      ),
                                    ),
                                  ),
                                  _DataCell(
                                    width: mlW,
                                    child: Text(
                                      formatOdds(b.moneyline?.home),
                                      semanticsLabel: _mlSemanticLabel(
                                        b.moneyline?.home,
                                        bestHome,
                                        worstHome,
                                      ),
                                      style: mlStyle(
                                        b.moneyline?.home,
                                        bestHome,
                                        worstHome,
                                      ),
                                    ),
                                  ),
                                  _DataCell(
                                    width: spreadW,
                                    child: Text(
                                      b.spread != null
                                          ? '${formatSpread(b.spread!.away.point)} (${formatOdds(b.spread!.away.price)})'
                                          : '—',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: CbbColors.slate700,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  _DataCell(
                                    width: spreadW,
                                    child: Text(
                                      b.spread != null
                                          ? '${formatSpread(b.spread!.home.point)} (${formatOdds(b.spread!.home.price)})'
                                          : '—',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: CbbColors.slate700,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  _DataCell(
                                    width: totalW,
                                    child: Text(
                                      b.total != null
                                          ? '${b.total!.over.point != null ? formatNumberCompact(b.total!.over.point!) : '—'} (${formatOdds(b.total!.over.price)} / ${formatOdds(b.total!.under.price)})'
                                          : '—',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: CbbColors.slate700,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        ),
        const SizedBox(height: 8),
        if (muted)
          const Text(
            'Pre-game prices. The game has started, so these lines can no longer be bet.',
            style: TextStyle(fontSize: 11, color: CbbColors.slate500),
          )
        else
          const Text.rich(
            TextSpan(
              style: TextStyle(fontSize: 11, color: CbbColors.slate500),
              children: [
                TextSpan(text: 'Moneyline: '),
                TextSpan(
                  text: 'green',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: CbbColors.emerald700,
                  ),
                ),
                TextSpan(text: ' = best price for that team, '),
                TextSpan(
                  text: 'red',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: CbbColors.rose600,
                  ),
                ),
                TextSpan(text: ' = worst. Always take the best number available.'),
              ],
            ),
          ),
      ],
    );
  }
}

class _MutedTableWrapper extends StatelessWidget {
  final bool muted;
  final Widget child;

  const _MutedTableWrapper({
    required this.muted,
    required this.child,
  });

  static const List<double> _grayscaleMatrix = <double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0,      0,      0,      1, 0,
  ];

  @override
  Widget build(BuildContext context) {
    if (!muted) return child;
    return Opacity(
      opacity: 0.55,
      child: ColorFiltered(
        colorFilter: const ColorFilter.matrix(_grayscaleMatrix),
        child: child,
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  final String text;
  final double width;

  const _HeaderCell({required this.text, required this.width});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Text(
          text.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.4,
            color: CbbColors.slate500,
          ),
        ),
      ),
    );
  }
}

class _DataCell extends StatelessWidget {
  final double width;
  final Widget child;

  const _DataCell({required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: child,
        ),
      ),
    );
  }
}
