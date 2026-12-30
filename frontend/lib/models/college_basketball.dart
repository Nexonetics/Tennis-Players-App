/// Data models for NCAA College Basketball odds, bookmaker lines, and ESPN
/// team records (matching `college_basketball.json` and `/college-basketball`).
library;

enum CbbSide { home, away }

enum CbbGender { men, women }

enum OddsSport {
  collegeBasketball(
    'college-basketball',
    'College',
    'College Basketball Odds',
    'college basketball',
  ),
  nba('nba', 'NBA', 'NBA Odds', 'NBA'),
  nfl('nfl', 'NFL', 'NFL Odds', 'NFL'),
  tennis('tennis', 'Tennis', 'Tennis Odds', 'tennis'),
  kalshiTennis(
    'kalshi-tennis',
    'Kalshi Tennis',
    'Kalshi Tennis',
    'Kalshi tennis',
  );

  final String slug;
  final String shortLabel;
  final String title;
  final String dataLabel;

  const OddsSport(this.slug, this.shortLabel, this.title, this.dataLabel);

  bool get isCollege => this == OddsSport.collegeBasketball;
  bool get isTennis => this == OddsSport.tennis;
  bool get isKalshiTennis => this == OddsSport.kalshiTennis;
  bool get hasGenderToggle => isCollege || isTennis;
}

enum CbbOddsStatus {
  ok,
  inactive,
  notFetched;

  static CbbOddsStatus fromJson(String? raw) {
    switch (raw) {
      case 'ok':
        return CbbOddsStatus.ok;
      case 'inactive':
        return CbbOddsStatus.inactive;
      default:
        return CbbOddsStatus.notFetched;
    }
  }
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

String? _asString(Object? value) => value?.toString();

Map<String, dynamic>? _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return null;
}

List<dynamic> _asList(Object? value) => value is List ? value : const [];

class CbbSources {
  final String odds;
  final String records;

  const CbbSources({
    required this.odds,
    required this.records,
  });

  factory CbbSources.fromJson(Map<String, dynamic> json) {
    return CbbSources(
      odds: _asString(json['odds']) ?? 'The Odds API',
      records: _asString(json['records']) ?? 'ESPN',
    );
  }
}

class CbbCredits {
  final int? remaining;
  final int? used;

  const CbbCredits({this.remaining, this.used});

  factory CbbCredits.fromJson(Map<String, dynamic> json) {
    return CbbCredits(
      remaining: _asInt(json['remaining']),
      used: _asInt(json['used']),
    );
  }
}

class CbbTeam {
  final String id;
  final String name;
  final String shortName;
  final String location;
  final String mascot;
  final String abbreviation;
  final String conference;
  final String? logo;
  final int wins;
  final int losses;
  final double? winPct;
  final String? record;
  final String? homeRecord;
  final String? awayRecord;
  final String? conferenceRecord;
  final String? vsApTop25;
  final String? streak;
  final double? ppg;
  final double? oppPpg;
  final double? pointDiff;
  final int? rank;
  final double? points;

  const CbbTeam({
    required this.id,
    required this.name,
    required this.shortName,
    required this.location,
    required this.mascot,
    required this.abbreviation,
    required this.conference,
    this.logo,
    required this.wins,
    required this.losses,
    this.winPct,
    this.record,
    this.homeRecord,
    this.awayRecord,
    this.conferenceRecord,
    this.vsApTop25,
    this.streak,
    this.ppg,
    this.oppPpg,
    this.pointDiff,
    this.rank,
    this.points,
  });

  factory CbbTeam.fromJson(Map<String, dynamic> json) {
    return CbbTeam(
      id: _asString(json['id']) ?? '',
      name: _asString(json['name']) ?? '',
      shortName: _asString(json['short_name']) ?? _asString(json['name']) ?? '',
      location: _asString(json['location']) ?? '',
      mascot: _asString(json['mascot']) ?? '',
      abbreviation: _asString(json['abbreviation']) ?? '',
      conference: _asString(json['conference']) ?? '',
      logo: _asString(json['logo']),
      wins: _asInt(json['wins']) ?? 0,
      losses: _asInt(json['losses']) ?? 0,
      winPct: _asDouble(json['win_pct']),
      record: _asString(json['record']),
      homeRecord: _asString(json['home_record']),
      awayRecord: _asString(json['away_record']),
      conferenceRecord: _asString(json['conference_record']),
      vsApTop25: _asString(json['vs_ap_top25']),
      streak: _asString(json['streak']),
      ppg: _asDouble(json['ppg']),
      oppPpg: _asDouble(json['opp_ppg']),
      pointDiff: _asDouble(json['point_diff']),
      rank: _asInt(json['rank']),
      points: _asDouble(json['points']),
    );
  }
}

class CbbGameSide {
  final String name;
  final String? teamId;
  final String? shortName;
  final String? logo;
  final String? conference;
  final String? record;
  final String? venueRecord;
  final String? conferenceRecord;
  final String? streak;
  final double? ppg;
  final double? oppPpg;
  final int? rank;
  final double? points;

  const CbbGameSide({
    required this.name,
    this.teamId,
    this.shortName,
    this.logo,
    this.conference,
    this.record,
    this.venueRecord,
    this.conferenceRecord,
    this.streak,
    this.ppg,
    this.oppPpg,
    this.rank,
    this.points,
  });

  String get displayName =>
      (shortName != null && shortName!.isNotEmpty) ? shortName! : name;

  factory CbbGameSide.fromJson(Map<String, dynamic> json) {
    return CbbGameSide(
      name: _asString(json['name']) ?? '',
      teamId: _asString(json['team_id']),
      shortName: _asString(json['short_name']),
      logo: _asString(json['logo']),
      conference: _asString(json['conference']),
      record: _asString(json['record']),
      venueRecord: _asString(json['venue_record']),
      conferenceRecord: _asString(json['conference_record']),
      streak: _asString(json['streak']),
      ppg: _asDouble(json['ppg']),
      oppPpg: _asDouble(json['opp_ppg']),
      rank: _asInt(json['rank']),
      points: _asDouble(json['points']),
    );
  }
}

class CbbPrice {
  final double? point;
  final double price;

  const CbbPrice({this.point, required this.price});

  factory CbbPrice.fromJson(Map<String, dynamic> json) {
    return CbbPrice(
      point: _asDouble(json['point']),
      price: _asDouble(json['price']) ?? 0,
    );
  }
}

class CbbMoneylineLine {
  final double home;
  final double away;

  const CbbMoneylineLine({required this.home, required this.away});

  double priceFor(CbbSide side) => side == CbbSide.home ? home : away;

  factory CbbMoneylineLine.fromJson(Map<String, dynamic> json) {
    return CbbMoneylineLine(
      home: _asDouble(json['home']) ?? 0,
      away: _asDouble(json['away']) ?? 0,
    );
  }
}

class CbbSpreadLine {
  final CbbPrice home;
  final CbbPrice away;

  const CbbSpreadLine({required this.home, required this.away});

  factory CbbSpreadLine.fromJson(Map<String, dynamic> json) {
    return CbbSpreadLine(
      home: CbbPrice.fromJson(_asMap(json['home']) ?? const {}),
      away: CbbPrice.fromJson(_asMap(json['away']) ?? const {}),
    );
  }
}

class CbbTotalLine {
  final CbbPrice over;
  final CbbPrice under;

  const CbbTotalLine({required this.over, required this.under});

  factory CbbTotalLine.fromJson(Map<String, dynamic> json) {
    return CbbTotalLine(
      over: CbbPrice.fromJson(_asMap(json['over']) ?? const {}),
      under: CbbPrice.fromJson(_asMap(json['under']) ?? const {}),
    );
  }
}

class CbbBookLine {
  final String key;
  final String title;
  final String? lastUpdate;
  final CbbMoneylineLine? moneyline;
  final CbbSpreadLine? spread;
  final CbbTotalLine? total;

  const CbbBookLine({
    required this.key,
    required this.title,
    this.lastUpdate,
    this.moneyline,
    this.spread,
    this.total,
  });

  factory CbbBookLine.fromJson(Map<String, dynamic> json) {
    final ml = _asMap(json['moneyline']);
    final sp = _asMap(json['spread']);
    final tot = _asMap(json['total']);
    return CbbBookLine(
      key: _asString(json['key']) ?? '',
      title: _asString(json['title']) ?? '',
      lastUpdate: _asString(json['last_update']),
      moneyline: ml != null ? CbbMoneylineLine.fromJson(ml) : null,
      spread: sp != null ? CbbSpreadLine.fromJson(sp) : null,
      total: tot != null ? CbbTotalLine.fromJson(tot) : null,
    );
  }
}

class CbbPriceQuote {
  final double price;
  final String book;

  const CbbPriceQuote({required this.price, required this.book});

  factory CbbPriceQuote.fromJson(Map<String, dynamic> json) {
    return CbbPriceQuote(
      price: _asDouble(json['price']) ?? 0,
      book: _asString(json['book']) ?? '',
    );
  }
}

class CbbBestMoneyline {
  final CbbPriceQuote? home;
  final CbbPriceQuote? away;

  const CbbBestMoneyline({this.home, this.away});

  CbbPriceQuote? forSide(CbbSide side) => side == CbbSide.home ? home : away;

  factory CbbBestMoneyline.fromJson(Map<String, dynamic> json) {
    final h = _asMap(json['home']);
    final a = _asMap(json['away']);
    return CbbBestMoneyline(
      home: h != null ? CbbPriceQuote.fromJson(h) : null,
      away: a != null ? CbbPriceQuote.fromJson(a) : null,
    );
  }
}

class CbbSideDoubles {
  final double home;
  final double away;

  const CbbSideDoubles({required this.home, required this.away});

  double forSide(CbbSide side) => side == CbbSide.home ? home : away;

  factory CbbSideDoubles.fromJson(Map<String, dynamic> json) {
    return CbbSideDoubles(
      home: _asDouble(json['home']) ?? 0,
      away: _asDouble(json['away']) ?? 0,
    );
  }
}

class CbbGame {
  final String id;
  final String commenceTime;
  final CbbGameSide home;
  final CbbGameSide away;
  final CbbBestMoneyline bestMoneyline;
  final CbbSideDoubles? fairWinProb;
  final CbbSideDoubles? consensusSpread;
  final double? consensusTotal;
  final List<CbbBookLine> books;

  const CbbGame({
    required this.id,
    required this.commenceTime,
    required this.home,
    required this.away,
    required this.bestMoneyline,
    this.fairWinProb,
    this.consensusSpread,
    this.consensusTotal,
    required this.books,
  });

  CbbGameSide side(CbbSide s) => s == CbbSide.home ? home : away;

  DateTime? get commenceDateTime => DateTime.tryParse(commenceTime)?.toUtc();

  factory CbbGame.fromJson(Map<String, dynamic> json) {
    final fair = _asMap(json['fair_win_prob']);
    final spread = _asMap(json['consensus_spread']);
    return CbbGame(
      id: _asString(json['id']) ?? '',
      commenceTime: _asString(json['commence_time']) ?? '',
      home: CbbGameSide.fromJson(_asMap(json['home']) ?? const {}),
      away: CbbGameSide.fromJson(_asMap(json['away']) ?? const {}),
      bestMoneyline: CbbBestMoneyline.fromJson(
        _asMap(json['best_moneyline']) ?? const {},
      ),
      fairWinProb: fair != null ? CbbSideDoubles.fromJson(fair) : null,
      consensusSpread: spread != null ? CbbSideDoubles.fromJson(spread) : null,
      consensusTotal: _asDouble(json['consensus_total']),
      books: _asList(json['books'])
          .map((e) => _asMap(e))
          .whereType<Map<String, dynamic>>()
          .map(CbbBookLine.fromJson)
          .toList(),
    );
  }
}

class CbbLeague {
  final String title;
  final String? season;
  final String oddsSportKey;
  final String recordsUpdatedAt;
  final String? oddsUpdatedAt;
  final CbbOddsStatus oddsStatus;
  final List<CbbGame> games;
  final List<String> unmatchedTeams;
  final List<CbbTeam> teams;

  const CbbLeague({
    required this.title,
    this.season,
    required this.oddsSportKey,
    required this.recordsUpdatedAt,
    this.oddsUpdatedAt,
    required this.oddsStatus,
    required this.games,
    required this.unmatchedTeams,
    required this.teams,
  });

  factory CbbLeague.fromJson(Map<String, dynamic> json) {
    return CbbLeague(
      title: _asString(json['title']) ?? '',
      season: _asString(json['season']),
      oddsSportKey: _asString(json['odds_sport_key']) ?? 'basketball_ncaab',
      recordsUpdatedAt: _asString(json['records_updated_at']) ?? '',
      oddsUpdatedAt: _asString(json['odds_updated_at']),
      oddsStatus: CbbOddsStatus.fromJson(_asString(json['odds_status'])),
      games: _asList(json['games'])
          .map((e) => _asMap(e))
          .whereType<Map<String, dynamic>>()
          .map(CbbGame.fromJson)
          .toList(),
      unmatchedTeams: _asList(json['unmatched_teams'])
          .map((e) => e.toString())
          .toList(),
      teams: _asList(json['teams'])
          .map((e) => _asMap(e))
          .whereType<Map<String, dynamic>>()
          .map(CbbTeam.fromJson)
          .toList(),
    );
  }
}

class CollegeBasketballData {
  final String generatedAt;
  final String? oddsPulledAt;
  final CbbSources sources;
  final String regions;
  final List<String> markets;
  final CbbLeague? men;
  final CbbLeague? women;
  final CbbLeague? nba;
  final CbbLeague? nfl;
  final CbbLeague? atp;
  final CbbLeague? wta;
  final CbbCredits? oddsApiCredits;

  const CollegeBasketballData({
    required this.generatedAt,
    this.oddsPulledAt,
    required this.sources,
    required this.regions,
    required this.markets,
    this.men,
    this.women,
    this.nba,
    this.nfl,
    this.atp,
    this.wta,
    this.oddsApiCredits,
  });

  CbbLeague? leagueFor(CbbGender gender) =>
      gender == CbbGender.women ? women : men;

  CbbLeague? leagueForSport(OddsSport sport, CbbGender gender) {
    switch (sport) {
      case OddsSport.collegeBasketball:
        return gender == CbbGender.women ? women : men;
      case OddsSport.tennis:
        return gender == CbbGender.women ? wta : atp;
      case OddsSport.nba:
        return nba;
      case OddsSport.nfl:
        return nfl;
      case OddsSport.kalshiTennis:
        return null;
    }
  }

  DateTime? get generatedDateTime => DateTime.tryParse(generatedAt)?.toUtc();

  static bool isValidPayload(Object? raw) {
    return raw is Map && raw.containsKey('leagues');
  }

  factory CollegeBasketballData.fromJson(Map<String, dynamic> json) {
    final leagues = _asMap(json['leagues']) ?? const {};
    final menMap = _asMap(leagues['men']);
    final womenMap = _asMap(leagues['women']);
    final nbaMap = _asMap(leagues['nba']);
    final nflMap = _asMap(leagues['nfl']);
    final atpMap = _asMap(leagues['atp']);
    final wtaMap = _asMap(leagues['wta']);
    final creditsMap = _asMap(json['odds_api_credits']);

    return CollegeBasketballData(
      generatedAt: _asString(json['generated_at']) ?? '',
      oddsPulledAt: _asString(json['odds_pulled_at']),
      sources: CbbSources.fromJson(_asMap(json['sources']) ?? const {}),
      regions: _asString(json['regions']) ?? 'us',
      markets: _asList(json['markets']).map((e) => e.toString()).toList(),
      men: menMap != null ? CbbLeague.fromJson(menMap) : null,
      women: womenMap != null ? CbbLeague.fromJson(womenMap) : null,
      nba: nbaMap != null ? CbbLeague.fromJson(nbaMap) : null,
      nfl: nflMap != null ? CbbLeague.fromJson(nflMap) : null,
      atp: atpMap != null ? CbbLeague.fromJson(atpMap) : null,
      wta: wtaMap != null ? CbbLeague.fromJson(wtaMap) : null,
      oddsApiCredits:
          creditsMap != null ? CbbCredits.fromJson(creditsMap) : null,
    );
  }
}
