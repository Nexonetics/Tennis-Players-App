/// Kalshi market analysis helpers: interpolating spread/total ladders,
/// identifying disagreements between Kalshi and sportsbooks, and formatting.
///
/// Mirrors `analyse`, `probAt`, `lineAtHalf`, and `kalshiDisagrees` in
/// `web/src/components/odds/KalshiPanel.tsx`.
library;

import '../models/college_basketball.dart';
import '../models/kalshi.dart';
import 'cbb_model.dart';

/// Kalshi vs sportsbooks win-probability gap worth flagging (5 percentage pts).
const double kKalshiWinGap = 0.05;

/// At the sportsbooks' spread/total line, Kalshi this far from 50% is flagged.
const double kKalshiLineEdge = 0.10;

String formatKalshiPct(double? p) =>
    p == null ? '–' : '${(p * 100).round()}%';

String formatKalshiPts(int n) => '$n ${n == 1 ? 'pt' : 'pts'}';

String formatKalshiLine(double v) {
  if ((v - v.roundToDouble()).abs() < 1e-9) {
    return v.round().toString();
  }
  return v.toString();
}

/// Probability at [x], interpolated along `[x, prob]` points sorted by `x`;
/// returns `null` outside their range.
double? kalshiProbAt(List<KalshiPoint> points, double x) {
  for (var i = 0; i < points.length; i++) {
    final pt = points[i];
    if (pt.x == x) return pt.prob;
    if (pt.x > x) {
      if (i == 0) return null;
      final prev = points[i - 1];
      return prev.prob +
          ((pt.prob - prev.prob) * (x - prev.x)) / (pt.x - prev.x);
    }
  }
  return null;
}

/// The line where the probability crosses 50%, rounded to the nearest 0.5.
double? kalshiLineAtHalf(List<KalshiPoint> points) {
  for (var i = 1; i < points.length; i++) {
    final q = points[i - 1];
    final p = points[i];
    if ((q.prob - 0.5) * (p.prob - 0.5) <= 0 && q.prob != p.prob) {
      final raw = q.x + ((0.5 - q.prob) * (p.x - q.x)) / (p.prob - q.prob);
      return (raw * 2).round() / 2.0;
    }
  }
  return null;
}

class KalshiSpreadView {
  final CbbSide fav;
  final double line;
  final double? cover;
  final CbbSide? kalshiSide;
  final double? kalshiLine;

  const KalshiSpreadView({
    required this.fav,
    required this.line,
    this.cover,
    this.kalshiSide,
    this.kalshiLine,
  });
}

class KalshiTotalView {
  final double? line;
  final double? over;
  final double? kalshi;

  const KalshiTotalView({
    this.line,
    this.over,
    this.kalshi,
  });
}

class KalshiAnalysisView {
  final KalshiSpreadView? spread;
  final KalshiTotalView? total;
  final List<String> reasons;

  const KalshiAnalysisView({
    this.spread,
    this.total,
    this.reasons = const [],
  });
}

KalshiAnalysisView analyseKalshiGame(
  CbbGame game,
  KalshiGame k,
  bool started,
) {
  final reasons = <String>[];
  final books = game.fairWinProb;

  if (!started && books != null) {
    for (final side in const [CbbSide.away, CbbSide.home]) {
      final p = k.sideFor(side).prob;
      final book = books.forSide(side);
      if (p != null && p - book >= kKalshiWinGap) {
        final diffPts = ((p - book) * 100).round();
        reasons.add(
          'Kalshi gives ${cbbTeamName(game, side)} ${formatKalshiPct(p)} to win; sportsbooks ${formatKalshiPct(book)} (+${formatKalshiPts(diffPts)}).',
        );
      }
    }
  }

  KalshiSpreadView? spread;
  if (k.spread.isNotEmpty) {
    List<KalshiPoint> sideLine(CbbSide side) => k.spread
        .where((r) => r.side == side)
        .map((r) => KalshiPoint(r.line, r.prob))
        .toList();

    final cs = game.consensusSpread;
    final CbbSide fav = cs != null
        ? (cs.home < 0 ? CbbSide.home : CbbSide.away)
        : ((k.home.prob ?? 0) >= (k.away.prob ?? 0)
            ? CbbSide.home
            : CbbSide.away);
    final double line = cs != null ? cs.forSide(fav).abs() : 0.0;
    final double? cover =
        cs != null && line > 0 ? kalshiProbAt(sideLine(fav), line) : null;

    CbbSide? kSide;
    double? kLine;
    for (final side in const [CbbSide.away, CbbSide.home]) {
      final l = kalshiLineAtHalf(sideLine(side));
      if (l != null) {
        kSide = side;
        kLine = l;
        break;
      }
    }

    spread = KalshiSpreadView(
      fav: fav,
      line: line,
      cover: cover,
      kalshiSide: kSide,
      kalshiLine: kLine,
    );

    if (!started && cover != null && (cover - 0.5).abs() >= kKalshiLineEdge) {
      reasons.add(
        'Kalshi gives ${cbbTeamName(game, fav)} ${formatKalshiPct(cover)} to cover −${formatKalshiLine(line)} (the sportsbooks\' line).',
      );
    }
  }

  KalshiTotalView? total;
  if (k.total.isNotEmpty) {
    final totalPoints =
        k.total.map((t) => KalshiPoint(t.line, t.prob)).toList();
    final line = game.consensusTotal;
    final over = line != null ? kalshiProbAt(totalPoints, line) : null;
    total = KalshiTotalView(
      line: line,
      over: over,
      kalshi: kalshiLineAtHalf(totalPoints),
    );
    if (!started && over != null && (over - 0.5).abs() >= kKalshiLineEdge) {
      final sideLabel = over > 0.5 ? 'the over' : 'the under';
      final prob = over > 0.5 ? over : 1 - over;
      reasons.add(
        'Kalshi has $sideLabel at ${formatKalshiPct(prob)} on ${formatKalshiLine(line!)} total points.',
      );
    }
  }

  return KalshiAnalysisView(spread: spread, total: total, reasons: reasons);
}

/// True when Kalshi and the sportsbooks disagree on this (not yet started) game.
bool kalshiDisagrees(CbbGame game, KalshiGame? k, bool started) {
  return k != null && !started && analyseKalshiGame(game, k, started).reasons.isNotEmpty;
}
