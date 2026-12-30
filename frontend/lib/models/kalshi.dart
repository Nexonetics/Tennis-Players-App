/// Data models for Kalshi prediction market prices, spreads, totals,
/// player props, price history charts, and the Kalshi Tennis board.
///
/// Mirrors `KalshiSide`, `KalshiGame`, `KalshiGameDetail`, `KalshiPrices`,
/// and `KalshiTennisBoard` in `web/src/types/index.ts`.
library;

import 'college_basketball.dart';

double? _kAsDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _kAsInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

String? _kAsString(Object? value) => value?.toString();

Map<String, dynamic>? _kAsMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return null;
}

List<dynamic> _kAsList(Object? value) => value is List ? value : const [];

class KalshiSide {
  final String? name;
  final String? ticker;
  final double? bid;
  final double? ask;
  final double? last;
  final double? prob;

  const KalshiSide({
    this.name,
    this.ticker,
    this.bid,
    this.ask,
    this.last,
    this.prob,
  });

  factory KalshiSide.fromJson(Map<String, dynamic> json) {
    return KalshiSide(
      name: _kAsString(json['name']),
      ticker: _kAsString(json['ticker']),
      bid: _kAsDouble(json['bid']),
      ask: _kAsDouble(json['ask']),
      last: _kAsDouble(json['last']),
      prob: _kAsDouble(json['prob']),
    );
  }
}

class KalshiPregame {
  final double home;
  final double away;

  const KalshiPregame({required this.home, required this.away});

  double probFor(CbbSide side) => side == CbbSide.home ? home : away;

  factory KalshiPregame.fromJson(Map<String, dynamic> json) {
    return KalshiPregame(
      home: _kAsDouble(json['home']) ?? 0.5,
      away: _kAsDouble(json['away']) ?? 0.5,
    );
  }
}

class KalshiSpreadEntry {
  final CbbSide side;
  final double line;
  final double prob;

  const KalshiSpreadEntry({
    required this.side,
    required this.line,
    required this.prob,
  });

  static KalshiSpreadEntry? fromRaw(Object? raw) {
    final list = _kAsList(raw);
    if (list.length < 3) return null;
    final sideStr = _kAsString(list[0]);
    if (sideStr != 'home' && sideStr != 'away') return null;
    final line = _kAsDouble(list[1]);
    final prob = _kAsDouble(list[2]);
    if (line == null || prob == null) return null;
    return KalshiSpreadEntry(
      side: sideStr == 'home' ? CbbSide.home : CbbSide.away,
      line: line,
      prob: prob,
    );
  }
}

class KalshiTotalEntry {
  final double line;
  final double prob;

  const KalshiTotalEntry({required this.line, required this.prob});

  static KalshiTotalEntry? fromRaw(Object? raw) {
    final list = _kAsList(raw);
    if (list.length < 2) return null;
    final line = _kAsDouble(list[0]);
    final prob = _kAsDouble(list[1]);
    if (line == null || prob == null) return null;
    return KalshiTotalEntry(line: line, prob: prob);
  }
}

class KalshiFuturesLine {
  final String label;
  final double? home;
  final double? away;

  const KalshiFuturesLine({
    required this.label,
    this.home,
    this.away,
  });

  double? probFor(CbbSide side) => side == CbbSide.home ? home : away;

  factory KalshiFuturesLine.fromJson(Map<String, dynamic> json) {
    return KalshiFuturesLine(
      label: _kAsString(json['label']) ?? 'Futures',
      home: _kAsDouble(json['home']),
      away: _kAsDouble(json['away']),
    );
  }
}

class KalshiGame {
  final String event;
  final String code;
  final String url;
  final String status; // 'open' | 'final'
  final CbbSide? winner;
  final KalshiSide home;
  final KalshiSide away;
  final KalshiPregame? pregame;
  final List<KalshiSpreadEntry> spread;
  final List<KalshiTotalEntry> total;
  final int props;
  final KalshiFuturesLine? futures;

  const KalshiGame({
    required this.event,
    required this.code,
    required this.url,
    required this.status,
    this.winner,
    required this.home,
    required this.away,
    this.pregame,
    this.spread = const [],
    this.total = const [],
    this.props = 0,
    this.futures,
  });

  bool get isFinal => status == 'final';

  KalshiSide sideFor(CbbSide side) => side == CbbSide.home ? home : away;

  factory KalshiGame.fromJson(Map<String, dynamic> json) {
    final winnerRaw = _kAsString(json['winner']);
    final CbbSide? winner = winnerRaw == 'home'
        ? CbbSide.home
        : (winnerRaw == 'away' ? CbbSide.away : null);

    final preMap = _kAsMap(json['pregame']);
    final futMap = _kAsMap(json['futures']);

    return KalshiGame(
      event: _kAsString(json['event']) ?? '',
      code: _kAsString(json['code']) ?? '',
      url: _kAsString(json['url']) ?? '',
      status: _kAsString(json['status']) ?? 'open',
      winner: winner,
      home: KalshiSide.fromJson(_kAsMap(json['home']) ?? const {}),
      away: KalshiSide.fromJson(_kAsMap(json['away']) ?? const {}),
      pregame: preMap != null ? KalshiPregame.fromJson(preMap) : null,
      spread: _kAsList(json['spread'])
          .map(KalshiSpreadEntry.fromRaw)
          .whereType<KalshiSpreadEntry>()
          .toList(),
      total: _kAsList(json['total'])
          .map(KalshiTotalEntry.fromRaw)
          .whereType<KalshiTotalEntry>()
          .toList(),
      props: _kAsInt(json['props']) ?? 0,
      futures: futMap != null ? KalshiFuturesLine.fromJson(futMap) : null,
    );
  }
}

class KalshiPrices {
  final String? fetchedAt;
  final Map<String, Map<String, KalshiGame>> leagues;

  const KalshiPrices({
    this.fetchedAt,
    required this.leagues,
  });

  factory KalshiPrices.fromJson(Map<String, dynamic> json) {
    final rawLeagues = _kAsMap(json['leagues']) ?? const {};
    final parsedLeagues = <String, Map<String, KalshiGame>>{};
    rawLeagues.forEach((leagueKey, gamesRaw) {
      final gamesMap = _kAsMap(gamesRaw);
      if (gamesMap == null) return;
      final parsedGames = <String, KalshiGame>{};
      gamesMap.forEach((gameId, gameRaw) {
        final gameJson = _kAsMap(gameRaw);
        if (gameJson != null) {
          parsedGames[gameId] = KalshiGame.fromJson(gameJson);
        }
      });
      parsedLeagues[leagueKey] = parsedGames;
    });

    return KalshiPrices(
      fetchedAt: _kAsString(json['fetched_at']),
      leagues: parsedLeagues,
    );
  }
}

class KalshiPoint {
  final double x;
  final double prob;

  const KalshiPoint(this.x, this.prob);
}

class KalshiPropLine {
  final String label;
  final double? line;
  final double prob;

  const KalshiPropLine({
    required this.label,
    this.line,
    required this.prob,
  });

  static KalshiPropLine? fromRaw(Object? raw) {
    final list = _kAsList(raw);
    if (list.length < 3) return null;
    final label = _kAsString(list[0]);
    final line = _kAsDouble(list[1]);
    final prob = _kAsDouble(list[2]);
    if (label == null || prob == null) return null;
    return KalshiPropLine(label: label, line: line, prob: prob);
  }
}

class KalshiPlayerProp {
  final String name;
  final List<KalshiPropLine> lines;

  const KalshiPlayerProp({required this.name, required this.lines});

  factory KalshiPlayerProp.fromJson(Map<String, dynamic> json) {
    return KalshiPlayerProp(
      name: _kAsString(json['name']) ?? '',
      lines: _kAsList(json['lines'])
          .map(KalshiPropLine.fromRaw)
          .whereType<KalshiPropLine>()
          .toList(),
    );
  }
}

class KalshiPropCategory {
  final String category;
  final List<KalshiPlayerProp> players;

  const KalshiPropCategory({required this.category, required this.players});

  factory KalshiPropCategory.fromJson(Map<String, dynamic> json) {
    return KalshiPropCategory(
      category: _kAsString(json['category']) ?? '',
      players: _kAsList(json['players'])
          .map(_kAsMap)
          .whereType<Map<String, dynamic>>()
          .map(KalshiPlayerProp.fromJson)
          .toList(),
    );
  }
}

class KalshiGameDetail {
  final int tipoff;
  final List<KalshiPoint> history;
  final List<KalshiPoint> live;
  final List<KalshiPropCategory> props;

  const KalshiGameDetail({
    required this.tipoff,
    required this.history,
    required this.live,
    required this.props,
  });

  static List<KalshiPoint> _parsePoints(Object? raw) {
    return _kAsList(raw)
        .map((item) {
          final pair = _kAsList(item);
          if (pair.length < 2) return null;
          final x = _kAsDouble(pair[0]);
          final p = _kAsDouble(pair[1]);
          if (x == null || p == null) return null;
          return KalshiPoint(x, p);
        })
        .whereType<KalshiPoint>()
        .toList();
  }

  factory KalshiGameDetail.fromJson(Map<String, dynamic> json) {
    return KalshiGameDetail(
      tipoff: _kAsInt(json['tipoff']) ?? 0,
      history: _parsePoints(json['history']),
      live: _parsePoints(json['live']),
      props: _kAsList(json['props'])
          .map(_kAsMap)
          .whereType<Map<String, dynamic>>()
          .map(KalshiPropCategory.fromJson)
          .toList(),
    );
  }
}

enum KalshiTennisMatchState {
  upcoming('upcoming', 'Upcoming'),
  live('live', 'Live'),
  finalState('final', 'Finished');

  final String slug;
  final String label;
  const KalshiTennisMatchState(this.slug, this.label);

  static KalshiTennisMatchState fromJson(String? raw) {
    switch (raw) {
      case 'live':
        return KalshiTennisMatchState.live;
      case 'final':
        return KalshiTennisMatchState.finalState;
      default:
        return KalshiTennisMatchState.upcoming;
    }
  }
}

class KalshiTennisPlayer {
  final String name;
  final double? prob;
  final double? ask;
  final int? rank;
  final int? points;
  final String? country;
  final String? flag;

  const KalshiTennisPlayer({
    required this.name,
    this.prob,
    this.ask,
    this.rank,
    this.points,
    this.country,
    this.flag,
  });

  factory KalshiTennisPlayer.fromJson(Map<String, dynamic> json) {
    return KalshiTennisPlayer(
      name: _kAsString(json['name']) ?? '',
      prob: _kAsDouble(json['prob']),
      ask: _kAsDouble(json['ask']),
      rank: _kAsInt(json['rank']),
      points: _kAsInt(json['points']),
      country: _kAsString(json['country']),
      flag: _kAsString(json['flag']),
    );
  }
}

class KalshiTennisMatch {
  final String event;
  final String url;
  final String tournament;
  final String start;
  final KalshiTennisMatchState state;
  final int? winner;
  final List<KalshiTennisPlayer> players;

  const KalshiTennisMatch({
    required this.event,
    required this.url,
    required this.tournament,
    required this.start,
    required this.state,
    this.winner,
    required this.players,
  });

  factory KalshiTennisMatch.fromJson(Map<String, dynamic> json) {
    return KalshiTennisMatch(
      event: _kAsString(json['event']) ?? '',
      url: _kAsString(json['url']) ?? '',
      tournament: _kAsString(json['tournament']) ?? '',
      start: _kAsString(json['start']) ?? '',
      state: KalshiTennisMatchState.fromJson(_kAsString(json['state'])),
      winner: _kAsInt(json['winner']),
      players: _kAsList(json['players'])
          .map(_kAsMap)
          .whereType<Map<String, dynamic>>()
          .map(KalshiTennisPlayer.fromJson)
          .toList(),
    );
  }
}

class KalshiTennisTour {
  final String key;
  final String label;
  final List<KalshiTennisMatch> matches;

  const KalshiTennisTour({
    required this.key,
    required this.label,
    required this.matches,
  });

  factory KalshiTennisTour.fromJson(Map<String, dynamic> json) {
    return KalshiTennisTour(
      key: _kAsString(json['key']) ?? '',
      label: _kAsString(json['label']) ?? '',
      matches: _kAsList(json['matches'])
          .map(_kAsMap)
          .whereType<Map<String, dynamic>>()
          .map(KalshiTennisMatch.fromJson)
          .toList(),
    );
  }
}

class KalshiTennisFuturePlayer {
  final String name;
  final double prob;

  const KalshiTennisFuturePlayer({required this.name, required this.prob});

  factory KalshiTennisFuturePlayer.fromJson(Map<String, dynamic> json) {
    return KalshiTennisFuturePlayer(
      name: _kAsString(json['name']) ?? '',
      prob: _kAsDouble(json['prob']) ?? 0.0,
    );
  }
}

class KalshiTennisFuture {
  final String event;
  final String tour; // 'atp' | 'wta'
  final String title;
  final String? subtitle;
  final String? close;
  final String url;
  final List<KalshiTennisFuturePlayer> players;

  const KalshiTennisFuture({
    required this.event,
    required this.tour,
    required this.title,
    this.subtitle,
    this.close,
    required this.url,
    required this.players,
  });

  factory KalshiTennisFuture.fromJson(Map<String, dynamic> json) {
    return KalshiTennisFuture(
      event: _kAsString(json['event']) ?? '',
      tour: _kAsString(json['tour']) ?? 'atp',
      title: _kAsString(json['title']) ?? '',
      subtitle: _kAsString(json['subtitle']),
      close: _kAsString(json['close']),
      url: _kAsString(json['url']) ?? '',
      players: _kAsList(json['players'])
          .map(_kAsMap)
          .whereType<Map<String, dynamic>>()
          .map(KalshiTennisFuturePlayer.fromJson)
          .toList(),
    );
  }
}

class KalshiTennisBoard {
  final String fetchedAt;
  final List<KalshiTennisTour> tours;
  final List<KalshiTennisFuture> futures;

  const KalshiTennisBoard({
    required this.fetchedAt,
    required this.tours,
    required this.futures,
  });

  factory KalshiTennisBoard.fromJson(Map<String, dynamic> json) {
    return KalshiTennisBoard(
      fetchedAt: _kAsString(json['fetched_at']) ?? '',
      tours: _kAsList(json['tours'])
          .map(_kAsMap)
          .whereType<Map<String, dynamic>>()
          .map(KalshiTennisTour.fromJson)
          .toList(),
      futures: _kAsList(json['futures'])
          .map(_kAsMap)
          .whereType<Map<String, dynamic>>()
          .map(KalshiTennisFuture.fromJson)
          .toList(),
    );
  }
}
