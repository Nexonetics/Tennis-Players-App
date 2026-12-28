/// College basketball match predictions, odds math, mismatch detection, and
/// betting leans.
///
/// Mirrors `web/src/lib/cbbModel.ts` and `web/src/components/cbb/shared.tsx`.
library;

import 'dart:math' as math;
import '../models/college_basketball.dart';
import '../services/cbb_live_scores_service.dart';

class CbbModelSettings {
  static const double homeCourtPts = 3.0;
  static const int marginShrinkGames = 8;
  static const int winPctPriorGames = 6;
  static const double winPctPts = 8.0;
  static const int venuePriorGames = 4;
  static const double venuePts = 3.0;
  static const double streakPtsPerGame = 0.25;
  static const double streakCapPts = 1.0;
  static const double marginSigmaPts = 11.0;
  static const double maxRecordsWeight = 0.35;
  static const int recordsWeightGames = 12;
  static const double minMoneylineEv = 0.03;
  static const double minMoneylineEdge = 0.02;
  static const double minValuePrice = -300.0;
  static const double maxValuePrice = 300.0;
  static const double minLineGapPts = 1.5;
  static const double maxSpreadForLean = 15.0;

  final double homeCourt;
  final int marginShrink;
  final int winPctPrior;
  final double winPctWeight;
  final int venuePrior;
  final double venueWeight;
  final double streakPerGame;
  final double streakCap;
  final double marginSigma;
  final double maxRecordsWt;
  final int recordsWtGames;
  final double minMlEv;
  final double minMlEdge;
  final double minValPrice;
  final double maxValPrice;
  final double minLineGap;
  final double maxSpreadLean;

  const CbbModelSettings({
    this.homeCourt = homeCourtPts,
    this.marginShrink = marginShrinkGames,
    this.winPctPrior = winPctPriorGames,
    this.winPctWeight = winPctPts,
    this.venuePrior = venuePriorGames,
    this.venueWeight = venuePts,
    this.streakPerGame = streakPtsPerGame,
    this.streakCap = streakCapPts,
    this.marginSigma = marginSigmaPts,
    this.maxRecordsWt = maxRecordsWeight,
    this.recordsWtGames = recordsWeightGames,
    this.minMlEv = minMoneylineEv,
    this.minMlEdge = minMoneylineEdge,
    this.minValPrice = minValuePrice,
    this.maxValPrice = maxValuePrice,
    this.minLineGap = minLineGapPts,
    this.maxSpreadLean = maxSpreadForLean,
  });

  static const CbbModelSettings college = CbbModelSettings();

  static const CbbModelSettings nba = CbbModelSettings(
    homeCourt: 2.5,
    marginShrink: 10,
    winPctPrior: 10,
    winPctWeight: 10.0,
    venuePrior: 6,
    venueWeight: 2.0,
    marginSigma: 12.5,
    maxRecordsWt: 0.30,
    recordsWtGames: 20,
    maxSpreadLean: 14.0,
  );

  static const CbbModelSettings nfl = CbbModelSettings(
    homeCourt: 1.5,
    marginShrink: 4,
    winPctPrior: 4,
    winPctWeight: 10.0,
    venuePrior: 3,
    venueWeight: 2.0,
    marginSigma: 13.5,
    maxRecordsWt: 0.30,
    recordsWtGames: 6,
    maxSpreadLean: 14.0,
  );

  static const CbbModelSettings tennis = CbbModelSettings(
    homeCourt: 0.0,
    marginSigma: 5.5,
    maxRecordsWt: 0.25,
    maxSpreadLean: 0.0,
    minLineGap: double.infinity,
  );

  static CbbModelSettings forSportKey(String oddsSportKey) {
    if (oddsSportKey.startsWith('tennis')) return tennis;
    if (oddsSportKey == 'basketball_nba') return nba;
    if (oddsSportKey == 'americanfootball_nfl') return nfl;
    return college;
  }
}

enum CbbConfidence {
  strong('Strong pick'),
  moderate('Moderate pick'),
  slight('Toss-up');

  final String label;
  const CbbConfidence(this.label);
}

enum CbbTotalPick { over, under }

enum CbbLeanKind {
  moneyline('Moneyline value'),
  spread('Spread lean'),
  total('Total lean');

  final String label;
  const CbbLeanKind(this.label);
}

class CbbPriceRange {
  final CbbPriceQuote? best;
  final CbbPriceQuote? worst;

  const CbbPriceRange({this.best, this.worst});
}

class CbbFactor {
  final String label;
  final String away;
  final String home;
  final CbbSide? favors;

  const CbbFactor({
    required this.label,
    required this.away,
    required this.home,
    this.favors,
  });
}

class CbbMoneylineValue {
  final CbbSide side;
  final double price;
  final String book;
  final double ev;
  final double edge;

  const CbbMoneylineValue({
    required this.side,
    required this.price,
    required this.book,
    required this.ev,
    required this.edge,
  });
}

class CbbSpreadLean {
  final CbbSide pick;
  final double line;
  final double projected;

  const CbbSpreadLean({
    required this.pick,
    required this.line,
    required this.projected,
  });
}

class CbbTotalLean {
  final CbbTotalPick pick;
  final double line;
  final double projected;

  const CbbTotalLean({
    required this.pick,
    required this.line,
    required this.projected,
  });
}

enum CbbMismatchKind { record, rank }

enum CbbPredictionBasis { records, rankings }

enum CbbUpsetKind { live, finalState }

class CbbUpset {
  final CbbUpsetKind kind;
  final CbbSide underdog;

  const CbbUpset({required this.kind, required this.underdog});
}

class CbbRecordOddsMismatch {
  final CbbSide side;
  final CbbMismatchKind kind;
  final double homeWinPct;
  final double awayWinPct;
  final int? homeRank;
  final int? awayRank;
  final double homePrice;
  final double awayPrice;

  const CbbRecordOddsMismatch({
    required this.side,
    this.kind = CbbMismatchKind.record,
    required this.homeWinPct,
    required this.awayWinPct,
    this.homeRank,
    this.awayRank,
    required this.homePrice,
    required this.awayPrice,
  });

  double winPctFor(CbbSide s) => s == CbbSide.home ? homeWinPct : awayWinPct;
  int? rankFor(CbbSide s) => s == CbbSide.home ? homeRank : awayRank;
  double priceFor(CbbSide s) => s == CbbSide.home ? homePrice : awayPrice;
}

class CbbLeanItem {
  final CbbLeanKind kind;
  final String label;
  final String detail;
  final double strength;

  const CbbLeanItem({
    required this.kind,
    required this.label,
    required this.detail,
    required this.strength,
  });
}

class CbbGamePrediction {
  final double homeWinProb;
  final double awayWinProb;
  final CbbSide pick;
  final double pickProb;
  final CbbConfidence confidence;
  final double? marketHomeProb;
  final double? recordsHomeProb;
  final double recordsWeight;
  final bool recordsDisagree;
  final CbbPredictionBasis basis;
  final bool smallSample;
  final double? projectedMargin;
  final double? projectedTotal;
  final List<String> reasons;
  final List<CbbFactor> factors;
  final CbbPriceRange homePriceRange;
  final CbbPriceRange awayPriceRange;
  final CbbMoneylineValue? moneylineValue;
  final CbbSpreadLean? spreadLean;
  final CbbTotalLean? totalLean;

  const CbbGamePrediction({
    required this.homeWinProb,
    required this.awayWinProb,
    required this.pick,
    required this.pickProb,
    required this.confidence,
    required this.marketHomeProb,
    required this.recordsHomeProb,
    required this.recordsWeight,
    required this.recordsDisagree,
    this.basis = CbbPredictionBasis.records,
    required this.smallSample,
    required this.projectedMargin,
    required this.projectedTotal,
    required this.reasons,
    required this.factors,
    required this.homePriceRange,
    required this.awayPriceRange,
    required this.moneylineValue,
    required this.spreadLean,
    required this.totalLean,
  });

  double winProbFor(CbbSide side) =>
      side == CbbSide.home ? homeWinProb : awayWinProb;

  CbbPriceRange priceRangeFor(CbbSide side) =>
      side == CbbSide.home ? homePriceRange : awayPriceRange;
}

// ---------------------------------------------------------------------------
// Formatting helpers
// ---------------------------------------------------------------------------

String formatNumberCompact(double value) {
  if (value == value.truncateToDouble()) {
    return value.toInt().toString();
  }
  return value.toString();
}

String formatOdds(double? price) {
  if (price == null) return '—';
  final rounded = price.round();
  return rounded > 0 ? '+$rounded' : '$rounded';
}

String formatSpread(double? point) {
  if (point == null) return '—';
  if (point == 0) return 'PK';
  final formatted = formatNumberCompact(point);
  return point > 0 ? '+$formatted' : formatted;
}

String formatPct(double p) {
  if (p >= 0.995) return '>99%';
  if (p <= 0.005) return '<1%';
  return '${(p * 100).round()}%';
}

String cbbTeamName(CbbGame game, CbbSide side) => game.side(side).displayName;

CbbSide otherSide(CbbSide side) =>
    side == CbbSide.home ? CbbSide.away : CbbSide.home;

// ---------------------------------------------------------------------------
// Odds math
// ---------------------------------------------------------------------------

double americanToDecimal(double price) {
  if (price == 0) return 1.0;
  return price > 0 ? 1 + price / 100 : 1 + 100 / -price;
}

double impliedProb(double price) {
  if (price == 0) return 0.5;
  return price > 0 ? 100 / (price + 100) : -price / (-price + 100);
}

/// Inverse standard normal CDF (Acklam's rational approximation).
double normalQuantile(double p) {
  final q0 = p.clamp(1e-9, 1 - 1e-9);
  const a = [
    -39.69683028665376,
    220.9460984245205,
    -275.9285104469687,
    138.357751867269,
    -30.66479806614716,
    2.506628277459239,
  ];
  const b = [
    -54.47609879822406,
    161.5858368580409,
    -155.6989798598866,
    66.80131188771972,
    -13.28068155288572,
  ];
  const c = [
    -0.007784894002430293,
    -0.3223964580411365,
    -2.400758277161838,
    -2.549732539343734,
    4.374664141464968,
    2.938163982698783,
  ];
  const d = [
    0.007784695709041462,
    0.3224671290700398,
    2.445134137142996,
    3.754408661907416,
  ];
  const low = 0.02425;
  if (q0 < low) {
    final q = math.sqrt(-2 * math.log(q0));
    return (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q +
            c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  if (q0 > 1 - low) {
    final q = math.sqrt(-2 * math.log(1 - q0));
    return -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q +
            c[5]) /
        ((((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1);
  }
  final q = q0 - 0.5;
  final r = q * q;
  return ((((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r +
              a[5]) *
          q) /
      (((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1);
}

/// Standard normal CDF (Abramowitz & Stegun 7.1.26).
double normalCdf(double x) {
  final z = x.abs() / math.sqrt2;
  final t = 1 / (1 + 0.3275911 * z);
  final erf = 1 -
      ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t -
                  0.284496736) *
              t +
          0.254829592) *
          t *
          math.exp(-z * z);
  return x >= 0 ? 0.5 * (1 + erf) : 0.5 * (1 - erf);
}

// ---------------------------------------------------------------------------
// Team numbers & mismatch detection
// ---------------------------------------------------------------------------

final RegExp _recordRegex = RegExp(r'^(\d+)-(\d+)');
final RegExp _streakRegex = RegExp(r'^([WL])(\d+)$');

({int wins, int losses})? parseRecord(String? record) {
  final match = _recordRegex.firstMatch(record ?? '');
  if (match == null) return null;
  return (
    wins: int.parse(match.group(1)!),
    losses: int.parse(match.group(2)!),
  );
}

int parseStreak(String? streak) {
  final match = _streakRegex.firstMatch(streak ?? '');
  if (match == null) return 0;
  final n = int.parse(match.group(2)!);
  return match.group(1) == 'W' ? n : -n;
}

CbbRecordOddsMismatch? findRecordOddsMismatch(CbbGame game) {
  final homeRank = game.home.rank;
  final awayRank = game.away.rank;
  if (homeRank != null && awayRank != null) {
    final hp = game.bestMoneyline.home?.price;
    final ap = game.bestMoneyline.away?.price;
    if (hp == null || ap == null || hp == ap || homeRank == awayRank) {
      return null;
    }
    final betterRanked = homeRank < awayRank ? CbbSide.home : CbbSide.away;
    final favourite = hp < ap ? CbbSide.home : CbbSide.away;
    if (betterRanked == favourite) return null;
    return CbbRecordOddsMismatch(
      side: betterRanked,
      kind: CbbMismatchKind.rank,
      homeWinPct: 0,
      awayWinPct: 0,
      homeRank: homeRank,
      awayRank: awayRank,
      homePrice: hp,
      awayPrice: ap,
    );
  }

  final home = parseRecord(game.home.record);
  final away = parseRecord(game.away.record);
  final homePrice = game.bestMoneyline.home?.price;
  final awayPrice = game.bestMoneyline.away?.price;
  if (home == null || away == null || homePrice == null || awayPrice == null) {
    return null;
  }
  final homeGames = home.wins + home.losses;
  final awayGames = away.wins + away.losses;
  if (homeGames == 0 || awayGames == 0) return null;

  final homeWinPct = home.wins / homeGames;
  final awayWinPct = away.wins / awayGames;
  if (homeWinPct == awayWinPct || homePrice == awayPrice) return null;

  final betterRecord = homeWinPct > awayWinPct ? CbbSide.home : CbbSide.away;
  final favourite = homePrice < awayPrice ? CbbSide.home : CbbSide.away;
  if (betterRecord == favourite) return null;

  return CbbRecordOddsMismatch(
    side: betterRecord,
    kind: CbbMismatchKind.record,
    homeWinPct: homeWinPct,
    awayWinPct: awayWinPct,
    homePrice: homePrice,
    awayPrice: awayPrice,
  );
}

/// The betting favorite trailing (live) or beaten (final). Null without a
/// market favorite or a score.
CbbUpset? findUpset(CbbGamePrediction? prediction, CbbLiveScore? live) {
  final marketHome = prediction?.marketHomeProb;
  if (marketHome == null || marketHome == 0.5 || live == null) return null;
  final favorite = marketHome > 0.5 ? CbbSide.home : CbbSide.away;
  final underdog = otherSide(favorite);
  if (live.state == CbbLiveState.finalState) {
    return live.winner == underdog
        ? CbbUpset(kind: CbbUpsetKind.finalState, underdog: underdog)
        : null;
  }
  final dog = live.scoreFor(underdog);
  final fav = live.scoreFor(favorite);
  if (live.state == CbbLiveState.live &&
      dog != null &&
      fav != null &&
      dog > fav) {
    return CbbUpset(kind: CbbUpsetKind.live, underdog: underdog);
  }
  return null;
}

double _regressedPct(({int wins, int losses}) rec, int priorGames) {
  return (rec.wins + priorGames / 2) / (rec.wins + rec.losses + priorGames);
}

String _signed(double v, [int digits = 1]) {
  return '${v > 0 ? '+' : ''}${v.toStringAsFixed(digits)}';
}

class _TeamNumbers {
  final ({int wins, int losses}) record;
  final int games;
  final double winPct;
  final ({int wins, int losses})? venue;
  final double? venuePct;
  final double? net;
  final double? shrunkNet;
  final int streak;
  final double? ppg;
  final double? oppPpg;

  const _TeamNumbers({
    required this.record,
    required this.games,
    required this.winPct,
    required this.venue,
    required this.venuePct,
    required this.net,
    required this.shrunkNet,
    required this.streak,
    required this.ppg,
    required this.oppPpg,
  });
}

_TeamNumbers? _teamNumbers(CbbGameSide side, CbbModelSettings s) {
  if (side.teamId == null || side.teamId!.isEmpty) return null;
  final record = parseRecord(side.record);
  if (record == null) return null;
  final games = record.wins + record.losses;
  if (games == 0) return null;

  final venue = parseRecord(side.venueRecord);
  final venueGames = venue != null ? venue.wins + venue.losses : 0;
  final hasScoring = side.ppg != null && side.oppPpg != null;
  final net = hasScoring ? side.ppg! - side.oppPpg! : null;

  return _TeamNumbers(
    record: record,
    games: games,
    winPct: _regressedPct(record, s.winPctPrior),
    venue: venue,
    venuePct:
        venue != null && venueGames > 0 ? _regressedPct(venue, s.venuePrior) : null,
    net: net,
    shrunkNet: net == null ? null : (net * games) / (games + s.marginShrink),
    streak: parseStreak(side.streak),
    ppg: side.ppg,
    oppPpg: side.oppPpg,
  );
}

enum _ContribKey { margin, record, venue, form, home }

class _RecordsModel {
  final double margin;
  final List<({_ContribKey key, double pts})> contributions;
  final double homeProb;
  final double? total;

  const _RecordsModel({
    required this.margin,
    required this.contributions,
    required this.homeProb,
    required this.total,
  });
}

_RecordsModel _recordsModel(
  _TeamNumbers home,
  _TeamNumbers away,
  CbbModelSettings s,
) {
  final contributions = <({_ContribKey key, double pts})>[
    (key: _ContribKey.home, pts: s.homeCourt),
  ];

  if (home.shrunkNet != null && away.shrunkNet != null) {
    contributions.add(
      (key: _ContribKey.margin, pts: home.shrunkNet! - away.shrunkNet!),
    );
  }
  contributions.add(
    (
      key: _ContribKey.record,
      pts: (home.winPct - away.winPct) * s.winPctWeight,
    ),
  );
  if (home.venuePct != null && away.venuePct != null) {
    contributions.add(
      (
        key: _ContribKey.venue,
        pts: (home.venuePct! - away.venuePct!) * s.venueWeight,
      ),
    );
  }
  double form(int n) =>
      (n * s.streakPerGame).clamp(-s.streakCap, s.streakCap);
  contributions.add(
    (key: _ContribKey.form, pts: form(home.streak) - form(away.streak)),
  );

  final margin = contributions.fold<double>(0.0, (sum, c) => sum + c.pts);
  final total = home.ppg != null &&
          home.oppPpg != null &&
          away.ppg != null &&
          away.oppPpg != null
      ? (home.ppg! + away.oppPpg!) / 2 + (away.ppg! + home.oppPpg!) / 2
      : null;

  return _RecordsModel(
    margin: margin,
    contributions: contributions,
    homeProb: normalCdf(margin / s.marginSigma),
    total: total,
  );
}

_RecordsModel? _rankingModel(CbbGame game, CbbModelSettings s) {
  final hp = game.home.points;
  final ap = game.away.points;
  if (hp == null || ap == null || hp <= 0 || ap <= 0) return null;
  final homeProb = hp / (hp + ap);
  final margin = _probToMargin(homeProb, s);
  return _RecordsModel(
    margin: margin,
    contributions: [(key: _ContribKey.record, pts: margin)],
    homeProb: homeProb,
    total: null,
  );
}

CbbPriceRange _priceRange(List<CbbBookLine> books, CbbSide side) {
  final quotes = <CbbPriceQuote>[];
  for (final book in books) {
    final ml = book.moneyline;
    if (ml != null) {
      quotes.add(CbbPriceQuote(price: ml.priceFor(side), book: book.title));
    }
  }
  if (quotes.isEmpty) return const CbbPriceRange();
  var best = quotes.first;
  var worst = quotes.first;
  for (final q in quotes.skip(1)) {
    if (q.price > best.price) best = q;
    if (q.price < worst.price) worst = q;
  }
  return CbbPriceRange(best: best, worst: worst);
}

double? _blend(double? market, double? records, double weight) {
  if (market != null && records != null) {
    return market + weight * (records - market);
  }
  return market ?? records;
}

double _marginToProb(double margin, CbbModelSettings s) =>
    normalCdf(margin / s.marginSigma);

double _probToMargin(double prob, CbbModelSettings s) =>
    normalQuantile(prob) * s.marginSigma;

CbbSide? _favorsHigher(double? h, double? a, double minGap) {
  if (h == null || a == null || (h - a).abs() < minGap) return null;
  return h > a ? CbbSide.home : CbbSide.away;
}

// ---------------------------------------------------------------------------
// Prediction entry point
// ---------------------------------------------------------------------------

CbbGamePrediction? predictGame(
  CbbGame game, {
  Map<String, CbbTeam>? teamsById,
  CbbModelSettings settings = CbbModelSettings.college,
}) {
  final s = settings;
  final home = _teamNumbers(game.home, s);
  final away = _teamNumbers(game.away, s);
  final ranked = home != null && away != null ? null : _rankingModel(game, s);
  final records =
      home != null && away != null ? _recordsModel(home, away, s) : ranked;

  final double recordsWeight;
  if (home != null && away != null) {
    final minGames = math.min(home.games, away.games);
    recordsWeight = (s.maxRecordsWt * minGames) / (minGames + s.recordsWtGames);
  } else if (ranked != null) {
    recordsWeight = s.maxRecordsWt;
  } else {
    recordsWeight = 0.0;
  }

  final double? spreadMargin =
      game.consensusSpread != null ? -game.consensusSpread!.home : null;
  final double? fairHome = game.fairWinProb?.home;
  final double? marketProbMargin =
      fairHome != null ? _probToMargin(fairHome, s) : spreadMargin;
  final double? marketHomeProb =
      fairHome ?? (spreadMargin != null ? _marginToProb(spreadMargin, s) : null);
  final double? recordsHomeProb = records?.homeProb;

  final blendedProbMargin =
      _blend(marketProbMargin, records?.margin, recordsWeight);
  if (blendedProbMargin == null) return null;

  final double homeProb;
  if (marketProbMargin == null) {
    homeProb = recordsHomeProb!;
  } else if (recordsWeight == 0 && fairHome != null) {
    homeProb = fairHome;
  } else {
    homeProb = _marginToProb(blendedProbMargin, s);
  }
  final awayProb = 1 - homeProb;

  final pick = homeProb >= 0.5 ? CbbSide.home : CbbSide.away;
  final pickProb = pick == CbbSide.home ? homeProb : awayProb;
  final confidence = pickProb >= 0.75
      ? CbbConfidence.strong
      : pickProb >= 0.6
          ? CbbConfidence.moderate
          : CbbConfidence.slight;

  final projectedMargin =
      _blend(spreadMargin ?? marketProbMargin, records?.margin, recordsWeight);
  final projectedTotal =
      _blend(game.consensusTotal, records?.total, recordsWeight);

  final recordsDisagree = marketHomeProb != null &&
      recordsHomeProb != null &&
      (marketHomeProb >= 0.5) != (recordsHomeProb >= 0.5);

  final homeRange = _priceRange(game.books, CbbSide.home);
  final awayRange = _priceRange(game.books, CbbSide.away);

  CbbMoneylineValue? moneylineValue;
  for (final side in const [CbbSide.home, CbbSide.away]) {
    final range = side == CbbSide.home ? homeRange : awayRange;
    final best = game.bestMoneyline.forSide(side) ?? range.best;
    if (best == null ||
        fairHome == null ||
        best.price < s.minValPrice ||
        best.price > s.maxValPrice) {
      continue;
    }
    final prob = side == CbbSide.home ? homeProb : awayProb;
    final ev = prob * americanToDecimal(best.price) - 1;
    final edge = prob - impliedProb(best.price);
    if (ev >= s.minMlEv &&
        edge >= s.minMlEdge &&
        (moneylineValue == null || ev > moneylineValue.ev)) {
      moneylineValue = CbbMoneylineValue(
        side: side,
        price: best.price,
        book: best.book,
        ev: ev,
        edge: edge,
      );
    }
  }

  CbbSpreadLean? spreadLean;
  if (game.consensusSpread != null &&
      spreadMargin != null &&
      projectedMargin != null &&
      records != null &&
      spreadMargin.abs() <= s.maxSpreadLean) {
    final gap = projectedMargin - spreadMargin;
    if (gap.abs() >= s.minLineGap) {
      final side = gap > 0 ? CbbSide.home : CbbSide.away;
      spreadLean = CbbSpreadLean(
        pick: side,
        line: game.consensusSpread!.forSide(side),
        projected: projectedMargin,
      );
    }
  }

  CbbTotalLean? totalLean;
  if (game.consensusTotal != null &&
      projectedTotal != null &&
      records?.total != null) {
    final gap = projectedTotal - game.consensusTotal!;
    if (gap.abs() >= s.minLineGap) {
      totalLean = CbbTotalLean(
        pick: gap > 0 ? CbbTotalPick.over : CbbTotalPick.under,
        line: game.consensusTotal!,
        projected: projectedTotal,
      );
    }
  }

  final factors = <CbbFactor>[];
  if (home != null && away != null) {
    factors.add(
      CbbFactor(
        label: 'Season record',
        away: '${away.record.wins}-${away.record.losses}',
        home: '${home.record.wins}-${home.record.losses}',
        favors: _favorsHigher(home.winPct, away.winPct, 0.02),
      ),
    );
    factors.add(
      CbbFactor(
        label: 'Home / road record',
        away: away.venue != null
            ? 'Road ${away.venue!.wins}-${away.venue!.losses}'
            : '—',
        home: home.venue != null
            ? 'Home ${home.venue!.wins}-${home.venue!.losses}'
            : '—',
        favors: _favorsHigher(home.venuePct, away.venuePct, 0.02),
      ),
    );
    factors.add(
      CbbFactor(
        label: 'Scoring margin / game',
        away: away.net != null ? _signed(away.net!) : '—',
        home: home.net != null ? _signed(home.net!) : '—',
        favors: _favorsHigher(home.net, away.net, 0.5),
      ),
    );
    factors.add(
      CbbFactor(
        label: 'Points scored / allowed',
        away: away.ppg != null && away.oppPpg != null
            ? '${away.ppg!.toStringAsFixed(1)} / ${away.oppPpg!.toStringAsFixed(1)}'
            : '—',
        home: home.ppg != null && home.oppPpg != null
            ? '${home.ppg!.toStringAsFixed(1)} / ${home.oppPpg!.toStringAsFixed(1)}'
            : '—',
      ),
    );
    factors.add(
      CbbFactor(
        label: 'Current streak',
        away: game.away.streak != null && game.away.streak != '-'
            ? game.away.streak!
            : '—',
        home: game.home.streak != null && game.home.streak != '-'
            ? game.home.streak!
            : '—',
        favors: home.streak == away.streak
            ? null
            : home.streak > away.streak
                ? CbbSide.home
                : CbbSide.away,
      ),
    );
  }

  final homeTeam = (teamsById != null && game.home.teamId != null)
      ? teamsById[game.home.teamId!]
      : null;
  final awayTeam = (teamsById != null && game.away.teamId != null)
      ? teamsById[game.away.teamId!]
      : null;
  if (homeTeam?.vsApTop25 != null || awayTeam?.vsApTop25 != null) {
    factors.add(
      CbbFactor(
        label: 'vs AP Top 25',
        away: awayTeam?.vsApTop25 ?? '—',
        home: homeTeam?.vsApTop25 ?? '—',
      ),
    );
  }
  if ((game.home.conference != null && game.home.conference!.isNotEmpty) ||
      (game.away.conference != null && game.away.conference!.isNotEmpty)) {
    final awayConf = [
      game.away.conference,
      game.away.conferenceRecord,
    ].where((s) => s != null && s.isNotEmpty).join(' · ');
    final homeConf = [
      game.home.conference,
      game.home.conferenceRecord,
    ].where((s) => s != null && s.isNotEmpty).join(' · ');
    factors.add(
      CbbFactor(
        label: 'Conference (record)',
        away: awayConf.isNotEmpty ? awayConf : '—',
        home: homeConf.isNotEmpty ? homeConf : '—',
      ),
    );
  }
  if (marketHomeProb != null) {
    factors.add(
      CbbFactor(
        label: fairHome != null
            ? 'Market win chance (no vig)'
            : 'Market win chance (from spread)',
        away: formatPct(1 - marketHomeProb),
        home: formatPct(marketHomeProb),
        favors: marketHomeProb == 0.5
            ? null
            : marketHomeProb > 0.5
                ? CbbSide.home
                : CbbSide.away,
      ),
    );
  }

  final reasons = <String>[];
  final pickNumbers = pick == CbbSide.home ? home : away;
  final otherNumbers = pick == CbbSide.home ? away : home;

  if (marketHomeProb != null) {
    final marketPick = marketHomeProb >= 0.5 ? CbbSide.home : CbbSide.away;
    final favProb = formatPct(math.max(marketHomeProb, 1 - marketHomeProb));
    reasons.add(
      marketPick == pick
          ? 'Sportsbooks make them $favProb favorites'
          : 'Close call: sportsbooks lean slightly the other way ($favProb)',
    );
  } else {
    reasons.add('No betting market yet — based on season records only');
  }

  if (records != null && pickNumbers != null && otherNumbers != null) {
    double toPick(double pts) => pick == CbbSide.home ? pts : -pts;
    final pickStreak =
        pick == CbbSide.home ? game.home.streak : game.away.streak;
    final labels = <_ContribKey, String>{
      _ContribKey.margin:
          'Better scoring margin (${_signed(pickNumbers.net ?? 0)} vs ${_signed(otherNumbers.net ?? 0)})',
      _ContribKey.record:
          'Stronger record (${pickNumbers.record.wins}-${pickNumbers.record.losses} vs ${otherNumbers.record.wins}-${otherNumbers.record.losses})',
      _ContribKey.venue: pick == CbbSide.home
          ? 'Better home record than their opponent’s road record'
          : 'Better road record than their opponent’s home record',
      _ContribKey.form: 'Better current form (${pickStreak ?? ''})',
      _ContribKey.home: 'Home-court advantage',
    };

    final topContribs = records.contributions
        .where((c) =>
            toPick(c.pts) >= 0.75 &&
            (c.key != _ContribKey.home || pick == CbbSide.home))
        .toList()
      ..sort((a, b) => toPick(b.pts).compareTo(toPick(a.pts)));

    for (final c in topContribs.take(2)) {
      reasons.add(labels[c.key]!);
    }
  }

  return CbbGamePrediction(
    homeWinProb: homeProb,
    awayWinProb: awayProb,
    pick: pick,
    pickProb: pickProb,
    confidence: confidence,
    marketHomeProb: marketHomeProb,
    recordsHomeProb: recordsHomeProb,
    recordsWeight: recordsWeight,
    recordsDisagree: recordsDisagree,
    basis:
        ranked != null ? CbbPredictionBasis.rankings : CbbPredictionBasis.records,
    smallSample:
        home != null && away != null && math.min(home.games, away.games) < 4,
    projectedMargin: projectedMargin,
    projectedTotal: projectedTotal,
    reasons: reasons,
    factors: factors,
    homePriceRange: homeRange,
    awayPriceRange: awayRange,
    moneylineValue: moneylineValue,
    spreadLean: spreadLean,
    totalLean: totalLean,
  );
}

List<CbbLeanItem> describeLeans(CbbGame game, CbbGamePrediction p) {
  final items = <CbbLeanItem>[];

  if (p.moneylineValue != null) {
    final v = p.moneylineValue!;
    items.add(
      CbbLeanItem(
        kind: CbbLeanKind.moneyline,
        label: '${cbbTeamName(game, v.side)} ML ${formatOdds(v.price)}',
        detail:
            'at ${v.book} · we give them ${formatPct(p.winProbFor(v.side))} vs ${formatPct(impliedProb(v.price))} implied by the price (EV +${(v.ev * 100).toStringAsFixed(1)}%)',
        strength: v.ev * 100,
      ),
    );
  }

  if (p.spreadLean != null) {
    final s = p.spreadLean!;
    final margin = s.pick == CbbSide.home ? s.projected : -s.projected;
    items.add(
      CbbLeanItem(
        kind: CbbLeanKind.spread,
        label: '${cbbTeamName(game, s.pick)} ${formatSpread(s.line)}',
        detail: margin >= 0
            ? 'we project them to win by ${margin.toStringAsFixed(1)}'
            : 'we project them to lose by only ${(-margin).toStringAsFixed(1)}',
        strength: (margin + s.line).abs(),
      ),
    );
  }

  if (p.totalLean != null) {
    final t = p.totalLean!;
    items.add(
      CbbLeanItem(
        kind: CbbLeanKind.total,
        label:
            '${t.pick == CbbTotalPick.over ? 'Over' : 'Under'} ${formatNumberCompact(t.line)}',
        detail: 'we project ${t.projected.toStringAsFixed(1)} total points',
        strength: (t.projected - t.line).abs(),
      ),
    );
  }

  return items;
}
