/// Live and final scores for College Basketball games from ESPN's public
/// scoreboard endpoint.
///
/// Mirrors `web/src/lib/cbbLiveScores.ts`.
library;

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/college_basketball.dart';

const String _espnScoreboardBase =
    'https://site.api.espn.com/apis/site/v2/sports/basketball';
const Duration _maxTipoffDrift = Duration(hours: 6);
const Duration _requestTimeout = Duration(seconds: 12);

enum CbbLiveState { live, finalState, off }

class CbbLiveScore {
  final CbbLiveState state;
  final String status;
  final int? home;
  final int? away;
  final CbbSide? winner;
  final bool changed;

  const CbbLiveScore({
    required this.state,
    required this.status,
    required this.home,
    required this.away,
    required this.winner,
    this.changed = false,
  });

  int? scoreFor(CbbSide side) => side == CbbSide.home ? home : away;

  CbbLiveScore copyWith({bool? changed}) {
    return CbbLiveScore(
      state: state,
      status: status,
      home: home,
      away: away,
      winner: winner,
      changed: changed ?? this.changed,
    );
  }
}

class EspnCbbGame {
  final String homeId;
  final String awayId;
  final String startsAt;
  final bool isPre;
  final CbbLiveState state;
  final String status;
  final int? home;
  final int? away;
  final CbbSide? winner;

  const EspnCbbGame({
    required this.homeId,
    required this.awayId,
    required this.startsAt,
    required this.isPre,
    required this.state,
    required this.status,
    required this.home,
    required this.away,
    required this.winner,
  });
}

String scoreboardSlug(String oddsSportKey) {
  return oddsSportKey == 'basketball_wncaab'
      ? 'womens-college-basketball'
      : 'mens-college-basketball';
}

DateTime _nthSundayUtc(int year, int month, int nth, int utcHour) {
  final first = DateTime.utc(year, month, 1);
  final offset = (DateTime.sunday - first.weekday) % 7;
  final day = 1 + offset + (nth - 1) * 7;
  return DateTime.utc(year, month, day, utcHour);
}

/// Converts a UTC timestamp to US Eastern wall-clock time (`America/New_York`)
/// using post-2007 US DST rules (2nd Sunday in March to 1st Sunday in November).
DateTime toEasternTime(DateTime time) {
  final utc = time.toUtc();
  final dstStart = _nthSundayUtc(utc.year, DateTime.march, 2, 7);
  final dstEnd = _nthSundayUtc(utc.year, DateTime.november, 1, 6);
  final isEdt = !utc.isBefore(dstStart) && utc.isBefore(dstEnd);
  return utc.add(Duration(hours: isEdt ? -4 : -5));
}

/// Formats an ISO-8601 timestamp into ESPN's US Eastern `YYYYMMDD` `dates` key.
String espnDay(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  final eastern = toEasternTime(parsed);
  final y = eastern.year.toString().padLeft(4, '0');
  final m = eastern.month.toString().padLeft(2, '0');
  final d = eastern.day.toString().padLeft(2, '0');
  return '$y$m$d';
}

int? _parseScore(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.round();
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  return int.tryParse(s) ?? double.tryParse(s)?.round();
}

Map<String, dynamic>? _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return null;
}

List<EspnCbbGame> parseEspnScoreboardEvents(Map<String, dynamic> data) {
  final events = data['events'];
  if (events is! List) return const [];

  final out = <EspnCbbGame>[];
  for (final rawEvent in events) {
    final event = _asMap(rawEvent);
    if (event == null) continue;
    final competitions = event['competitions'];
    if (competitions is! List || competitions.isEmpty) continue;
    final comp = _asMap(competitions.first);
    if (comp == null) continue;

    final competitors = comp['competitors'];
    if (competitors is! List) continue;

    Map<String, dynamic>? home;
    Map<String, dynamic>? away;
    for (final rawComp in competitors) {
      final c = _asMap(rawComp);
      if (c == null) continue;
      if (c['homeAway'] == 'home') home = c;
      if (c['homeAway'] == 'away') away = c;
    }

    final homeId = _asMap(home?['team'])?['id']?.toString();
    final awayId = _asMap(away?['team'])?['id']?.toString();
    if (homeId == null ||
        homeId.isEmpty ||
        awayId == null ||
        awayId.isEmpty) {
      continue;
    }

    final statusType = _asMap(_asMap(event['status'])?['type']);
    final rawState = statusType?['state']?.toString();
    final completed = statusType?['completed'] == true;
    final isPre = rawState == 'pre';
    final CbbLiveState state;
    if (rawState == 'in') {
      state = CbbLiveState.live;
    } else if (completed) {
      state = CbbLiveState.finalState;
    } else {
      state = CbbLiveState.off;
    }

    final homeWinner = home?['winner'] == true;
    final awayWinner = away?['winner'] == true;
    final CbbSide? winner =
        homeWinner ? CbbSide.home : (awayWinner ? CbbSide.away : null);

    out.add(
      EspnCbbGame(
        homeId: homeId,
        awayId: awayId,
        startsAt: comp['date']?.toString() ?? event['date']?.toString() ?? '',
        isPre: isPre,
        state: state,
        status: statusType?['shortDetail']?.toString() ?? '',
        home: isPre ? null : _parseScore(home?['score']),
        away: isPre ? null : _parseScore(away?['score']),
        winner: winner,
      ),
    );
  }
  return out;
}

/// Matches an odds game to an ESPN scoreboard entry, swapping sides back if
/// ESPN and the sportsbooks reversed home/away (e.g. neutral-site games).
CbbLiveScore? findCbbScore(CbbGame game, List<EspnCbbGame> espnGames) {
  final homeId = game.home.teamId;
  final awayId = game.away.teamId;
  if (homeId == null || awayId == null) return null;

  final tipoff = game.commenceDateTime;
  if (tipoff == null) return null;

  for (final e in espnGames) {
    final sameWay = e.homeId == homeId && e.awayId == awayId;
    final reversed = e.homeId == awayId && e.awayId == homeId;
    if (!sameWay && !reversed) continue;

    final espnStart = DateTime.tryParse(e.startsAt)?.toUtc();
    if (espnStart == null) continue;
    if (espnStart.difference(tipoff).abs() > _maxTipoffDrift) continue;
    if (e.isPre) return null;

    CbbSide? flip(CbbSide? side) {
      if (side == null) return null;
      return side == CbbSide.home ? CbbSide.away : CbbSide.home;
    }

    return CbbLiveScore(
      state: e.state,
      status: e.status,
      home: sameWay ? e.home : e.away,
      away: sameWay ? e.away : e.home,
      winner: sameWay ? e.winner : flip(e.winner),
    );
  }
  return null;
}

class CbbLiveScoresService {
  final http.Client _client;
  final bool _ownsClient;

  CbbLiveScoresService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  Future<List<EspnCbbGame>> fetchScoreboard(String slug, String day) async {
    final uri = Uri.parse(
      '$_espnScoreboardBase/$slug/scoreboard?dates=$day&groups=50&limit=500',
    );
    final response = await _client.get(uri).timeout(_requestTimeout);
    if (response.statusCode != 200) {
      throw Exception('College basketball scores: HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    final map = _asMap(decoded);
    if (map == null) return const [];
    return parseEspnScoreboardEvents(map);
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
