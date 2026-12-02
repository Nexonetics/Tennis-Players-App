import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/domain/cbb_model.dart';
import 'package:frontend/models/college_basketball.dart';

CbbGame _sampleGame({
  String id = 'g1',
  String commenceTime = '2026-12-02T23:00:00Z',
  String? homeTeamId = '1',
  String? awayTeamId = '2',
  String? homeRecord = '7-1',
  String? awayRecord = '3-5',
  String? homeVenueRecord = '5-0',
  String? awayVenueRecord = '1-4',
  String? homeStreak = 'W4',
  String? awayStreak = 'L2',
  double? homePpg = 84.0,
  double? homeOppPpg = 66.0,
  double? awayPpg = 69.0,
  double? awayOppPpg = 75.0,
  double? bestHomePrice = -180,
  double? bestAwayPrice = 160,
  double? fairHome = 0.62,
  double? consensusSpreadHome = -4.5,
  double? consensusTotal = 148.5,
  List<CbbBookLine>? books,
}) {
  return CbbGame(
    id: id,
    commenceTime: commenceTime,
    home: CbbGameSide(
      name: 'Home Wildcats',
      shortName: 'Home',
      teamId: homeTeamId,
      conference: 'Big 12',
      record: homeRecord,
      venueRecord: homeVenueRecord,
      conferenceRecord: '2-0',
      streak: homeStreak,
      ppg: homePpg,
      oppPpg: homeOppPpg,
    ),
    away: CbbGameSide(
      name: 'Away Bulldogs',
      shortName: 'Away',
      teamId: awayTeamId,
      conference: 'SEC',
      record: awayRecord,
      venueRecord: awayVenueRecord,
      conferenceRecord: '0-2',
      streak: awayStreak,
      ppg: awayPpg,
      oppPpg: awayOppPpg,
    ),
    bestMoneyline: CbbBestMoneyline(
      home: bestHomePrice != null
          ? CbbPriceQuote(price: bestHomePrice, book: 'DraftKings')
          : null,
      away: bestAwayPrice != null
          ? CbbPriceQuote(price: bestAwayPrice, book: 'FanDuel')
          : null,
    ),
    fairWinProb: fairHome != null
        ? CbbSideDoubles(home: fairHome, away: 1 - fairHome)
        : null,
    consensusSpread: consensusSpreadHome != null
        ? CbbSideDoubles(home: consensusSpreadHome, away: -consensusSpreadHome)
        : null,
    consensusTotal: consensusTotal,
    books: books ??
        [
          CbbBookLine(
            key: 'draftkings',
            title: 'DraftKings',
            moneyline: CbbMoneylineLine(
              home: bestHomePrice ?? -180,
              away: bestAwayPrice ?? 160,
            ),
            spread: CbbSpreadLine(
              home: CbbPrice(point: consensusSpreadHome ?? -4.5, price: -110),
              away: CbbPrice(
                point: -(consensusSpreadHome ?? -4.5),
                price: -110,
              ),
            ),
            total: CbbTotalLine(
              over: CbbPrice(point: consensusTotal ?? 148.5, price: -110),
              under: CbbPrice(point: consensusTotal ?? 148.5, price: -110),
            ),
          ),
        ],
  );
}

void main() {
  group('Odds math and formatting', () {
    test('americanToDecimal converts positive and negative odds', () {
      expect(americanToDecimal(150), closeTo(2.5, 1e-6));
      expect(americanToDecimal(-200), closeTo(1.5, 1e-6));
    });

    test('impliedProb computes breakeven probability', () {
      expect(impliedProb(100), closeTo(0.5, 1e-6));
      expect(impliedProb(-200), closeTo(2 / 3, 1e-6));
      expect(impliedProb(200), closeTo(1 / 3, 1e-6));
    });

    test('normalCdf and normalQuantile invert accurately', () {
      for (final p in [0.05, 0.2, 0.5, 0.73, 0.95]) {
        expect(normalCdf(normalQuantile(p)), closeTo(p, 1e-5));
      }
      expect(normalCdf(0), closeTo(0.5, 1e-6));
    });

    test('formatting helpers match web behavior', () {
      expect(formatOdds(115), '+115');
      expect(formatOdds(-127), '-127');
      expect(formatOdds(null), '—');

      expect(formatSpread(0), 'PK');
      expect(formatSpread(2.0), '+2');
      expect(formatSpread(-2.5), '-2.5');
      expect(formatSpread(null), '—');

      expect(formatPct(0.996), '>99%');
      expect(formatPct(0.004), '<1%');
      expect(formatPct(0.543), '54%');

      expect(formatNumberCompact(149.0), '149');
      expect(formatNumberCompact(155.5), '155.5');
    });

    test('parseRecord and parseStreak handle valid and invalid inputs', () {
      expect(parseRecord('12-3'), (wins: 12, losses: 3));
      expect(parseRecord(null), isNull);
      expect(parseRecord('invalid'), isNull);

      expect(parseStreak('W5'), 5);
      expect(parseStreak('L3'), -3);
      expect(parseStreak('-'), 0);
      expect(parseStreak(null), 0);
    });
  });

  group('findRecordOddsMismatch', () {
    test('detects when better-record team is underdog', () {
      final game = _sampleGame(
        homeRecord: '8-1',
        awayRecord: '4-5',
        bestHomePrice: 135,
        bestAwayPrice: -155,
      );
      final mismatch = findRecordOddsMismatch(game);
      expect(mismatch, isNotNull);
      expect(mismatch!.side, CbbSide.home);
      expect(mismatch.priceFor(CbbSide.home), 135);
    });

    test('returns null when better-record team is favorite', () {
      final game = _sampleGame(
        homeRecord: '8-1',
        awayRecord: '4-5',
        bestHomePrice: -220,
        bestAwayPrice: 185,
      );
      expect(findRecordOddsMismatch(game), isNull);
    });
  });

  group('predictGame and describeLeans', () {
    test('blends market and strong home records and flags spread/ML/total leans', () {
      final game = _sampleGame(
        homeRecord: '12-0',
        awayRecord: '2-10',
        homePpg: 92.0,
        homeOppPpg: 62.0,
        awayPpg: 64.0,
        awayOppPpg: 82.0,
        bestHomePrice: -120,
        bestAwayPrice: 105,
        fairHome: 0.54,
        consensusSpreadHome: -2.0,
        consensusTotal: 140.0,
      );

      final prediction = predictGame(game);
      expect(prediction, isNotNull);
      expect(prediction!.pick, CbbSide.home);
      expect(prediction.homeWinProb, greaterThan(0.54));
      expect(prediction.smallSample, isFalse);
      expect(prediction.moneylineValue, isNotNull);
      expect(prediction.moneylineValue!.side, CbbSide.home);
      expect(prediction.spreadLean, isNotNull);
      expect(prediction.spreadLean!.pick, CbbSide.home);
      expect(prediction.totalLean, isNotNull);
      expect(prediction.factors, isNotEmpty);
      expect(prediction.reasons, isNotEmpty);

      final leans = describeLeans(game, prediction);
      expect(leans.map((l) => l.kind), contains(CbbLeanKind.moneyline));
      expect(leans.map((l) => l.kind), contains(CbbLeanKind.spread));
    });

    test('detects upset watch when records disagree with market', () {
      final game = _sampleGame(
        homeRecord: '10-1',
        awayRecord: '3-8',
        homePpg: 82.0,
        homeOppPpg: 64.0,
        awayPpg: 65.0,
        awayOppPpg: 76.0,
        bestHomePrice: 130,
        bestAwayPrice: -150,
        fairHome: 0.42,
        consensusSpreadHome: 3.5,
      );

      final prediction = predictGame(game);
      expect(prediction, isNotNull);
      expect(prediction!.recordsDisagree, isTrue);
    });

    test('flags smallSample when min games < 4', () {
      final game = _sampleGame(homeRecord: '2-0', awayRecord: '8-1');
      final prediction = predictGame(game);
      expect(prediction, isNotNull);
      expect(prediction!.smallSample, isTrue);
    });

    test('suppresses spread lean when consensus spread exceeds maxSpreadForLean', () {
      final game = _sampleGame(
        homeRecord: '12-0',
        awayRecord: '0-12',
        bestHomePrice: -2000,
        bestAwayPrice: 1100,
        fairHome: 0.96,
        consensusSpreadHome: -24.5,
      );

      final prediction = predictGame(game);
      expect(prediction, isNotNull);
      expect(prediction!.spreadLean, isNull);
      expect(prediction.moneylineValue, isNull);
    });

    test('returns null when neither market nor team records exist', () {
      final game = _sampleGame(
        homeTeamId: null,
        awayTeamId: null,
        bestHomePrice: null,
        bestAwayPrice: null,
        fairHome: null,
        consensusSpreadHome: null,
        consensusTotal: null,
        books: const [],
      );
      expect(predictGame(game), isNull);
    });
  });
}
