/// Live and final scores for College Basketball games from ESPN's public
/// scoreboard endpoint.
///
/// Mirrors `web/src/lib/cbbLiveScores.ts`.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/college_basketball.dart';
import 'logging_http_client.dart';

const String _espnScoreboardBase =
    'https://site.api.espn.com/apis/site/v2/sports';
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

class EspnCbbTeam {
  final String name;
  final String shortName;
  final String? logo;
  final String? record;

  const EspnCbbTeam({
    this.name = '',
    this.shortName = '',
    this.logo,
    this.record,
  });
}

class EspnCbbGame {
  final String id;
  final String homeId;
  final String awayId;
  final EspnCbbTeam homeTeam;
  final EspnCbbTeam awayTeam;
  final String startsAt;
  final bool isPre;
  final CbbLiveState state;
  final String status;
  final int? home;
  final int? away;
  final CbbSide? winner;

  const EspnCbbGame({
    this.id = '',
    required this.homeId,
    required this.awayId,
    this.homeTeam = const EspnCbbTeam(),
    this.awayTeam = const EspnCbbTeam(),
    required this.startsAt,
    required this.isPre,
    required this.state,
    required this.status,
    required this.home,
    required this.away,
    required this.winner,
  });
}

const Map<String, String> _scoreboardSlugs = {
  'basketball_wncaab': 'basketball/womens-college-basketball',
  'basketball_nba': 'basketball/nba',
  'americanfootball_nfl': 'football/nfl',
  'tennis_atp': 'tennis/atp',
  'tennis_wta': 'tennis/wta',
};

String scoreboardSlug(String oddsSportKey) {
  return _scoreboardSlugs[oddsSportKey] ?? 'basketball/mens-college-basketball';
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

String _formatYyyyMmDd(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y$m$day';
}

/// Formats an ISO-8601 timestamp into ESPN's US Eastern `YYYYMMDD` `dates` key.
String espnDay(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  return _formatYyyyMmDd(toEasternTime(parsed));
}

/// Returns the last [count] US Eastern calendar dates as `YYYYMMDD`, newest first.
List<String> recentEspnDays(int count, [DateTime? now]) {
  if (count <= 0) return const [];
  final eastern = toEasternTime(now ?? DateTime.now());
  return List.generate(count, (i) {
    final date = DateTime.utc(eastern.year, eastern.month, eastern.day - i);
    return _formatYyyyMmDd(date);
  });
}

/// Today and the next [count - 1] US Eastern dates as `YYYYMMDD`, oldest first.
List<String> upcomingEspnDays(int count, [DateTime? now]) {
  if (count <= 0) return const [];
  final eastern = toEasternTime(now ?? DateTime.now());
  return List.generate(count, (i) {
    final date = DateTime.utc(eastern.year, eastern.month, eastern.day + i);
    return _formatYyyyMmDd(date);
  });
}

/// Formats an ESPN `YYYYMMDD` key for display (e.g. `Sun, Dec 6`).
String formatEspnDay(String day) {
  if (day.length != 8) return day;
  final y = int.tryParse(day.substring(0, 4));
  final m = int.tryParse(day.substring(4, 6));
  final d = int.tryParse(day.substring(6, 8));
  if (y == null || m == null || d == null) return day;
  return DateFormat('EEE, MMM d').format(DateTime.utc(y, m, d));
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

EspnCbbTeam _parseEspnTeam(Map<String, dynamic>? comp) {
  final team = _asMap(comp?['team']);
  final displayName = team?['displayName']?.toString().trim() ?? '';
  final shortDisplayName = team?['shortDisplayName']?.toString().trim() ?? '';
  final teamName = team?['name']?.toString().trim() ?? '';
  final logoRaw = team?['logo']?.toString().trim();
  String? record;
  final records = comp?['records'];
  if (records is List) {
    for (final rawRec in records) {
      final rec = _asMap(rawRec);
      if (rec?['type'] == 'total') {
        final summary = rec?['summary']?.toString().trim();
        if (summary != null && summary.isNotEmpty) {
          record = summary;
        }
        break;
      }
    }
  }
  return EspnCbbTeam(
    name: displayName.isNotEmpty
        ? displayName
        : (shortDisplayName.isNotEmpty ? shortDisplayName : teamName),
    shortName: shortDisplayName.isNotEmpty
        ? shortDisplayName
        : (teamName.isNotEmpty ? teamName : displayName),
    logo: (logoRaw != null && logoRaw.isNotEmpty) ? logoRaw : null,
    record: record,
  );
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

    final startsAt = comp['date']?.toString() ?? event['date']?.toString() ?? '';
    final rawId = event['id']?.toString().trim() ?? '';
    final id = rawId.isNotEmpty ? rawId : '$awayId-$homeId-$startsAt';

    out.add(
      EspnCbbGame(
        id: id,
        homeId: homeId,
        awayId: awayId,
        homeTeam: _parseEspnTeam(home),
        awayTeam: _parseEspnTeam(away),
        startsAt: startsAt,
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

EspnCbbTeam _parseTennisPlayer(Map<String, dynamic>? comp) {
  final athlete = _asMap(comp?['athlete']);
  final displayName = athlete?['displayName']?.toString().trim() ?? '';
  final lastName = athlete?['lastName']?.toString().trim() ?? '';
  final flagRaw = athlete?['flag'];
  String? logo;
  if (flagRaw is String && flagRaw.trim().isNotEmpty) {
    logo = flagRaw.trim();
  } else if (flagRaw is Map) {
    final href = flagRaw['href']?.toString().trim();
    if (href != null && href.isNotEmpty) logo = href;
  }
  return EspnCbbTeam(
    name: displayName,
    shortName: lastName.isNotEmpty ? lastName : displayName,
    logo: logo,
  );
}

/// Tennis scoreboard: tournaments -> singles draws -> matches.
/// Score = sets won (current set excluded while live).
List<EspnCbbGame> parseTennisScoreboardEvents(
  Map<String, dynamic> data,
  String day,
) {
  final events = data['events'];
  if (events is! List) return const [];

  final out = <EspnCbbGame>[];
  for (final rawEvent in events) {
    final event = _asMap(rawEvent);
    if (event == null) continue;
    final groupings = event['groupings'];
    if (groupings is! List) continue;
    for (final rawGroup in groupings) {
      final group = _asMap(rawGroup);
      final groupName =
          _asMap(group?['grouping'])?['displayName']?.toString() ?? '';
      if (!groupName.contains('Singles')) continue;
      final comps = group?['competitions'];
      if (comps is! List) continue;

      for (final rawComp in comps) {
        final comp = _asMap(rawComp);
        if (comp == null) continue;
        final startsAt = comp['date']?.toString() ?? '';
        if (startsAt.isEmpty || espnDay(startsAt) != day) continue;

        final competitors = comp['competitors'];
        if (competitors is! List) continue;
        Map<String, dynamic>? home;
        Map<String, dynamic>? away;
        for (final rawC in competitors) {
          final c = _asMap(rawC);
          if (c == null) continue;
          if (c['homeAway'] == 'home') home = c;
          if (c['homeAway'] == 'away') away = c;
        }
        final homeId = home?['id']?.toString();
        final awayId = away?['id']?.toString();
        if (homeId == null ||
            homeId.isEmpty ||
            awayId == null ||
            awayId.isEmpty) {
          continue;
        }

        final statusType = _asMap(_asMap(comp['status'])?['type']);
        final rawState = statusType?['state']?.toString();
        final completed = statusType?['completed'] == true;
        final isPre = rawState == 'pre';
        final CbbLiveState state = rawState == 'in'
            ? CbbLiveState.live
            : (completed ? CbbLiveState.finalState : CbbLiveState.off);

        List<int> lineGames(Map<String, dynamic>? side) {
          final lines = side?['linescores'];
          if (lines is! List) return const [];
          return lines
              .map((l) => _parseScore(_asMap(l)?['value']) ?? 0)
              .toList();
        }

        final games1 = lineGames(home);
        final games2 = lineGames(away);
        final doneSets =
            math.max(0, state == CbbLiveState.live ? games1.length - 1 : games1.length);
        int setsWon(List<int> mine, List<int> theirs) {
          var count = 0;
          for (var i = 0; i < doneSets && i < mine.length; i++) {
            final t = i < theirs.length ? theirs[i] : 0;
            if (mine[i] > t) count++;
          }
          return count;
        }

        final homeWinner = home?['winner'] == true;
        final awayWinner = away?['winner'] == true;
        final CbbSide? winner =
            homeWinner ? CbbSide.home : (awayWinner ? CbbSide.away : null);
        final rawId = comp['id']?.toString().trim() ?? '';

        out.add(
          EspnCbbGame(
            id: rawId.isNotEmpty ? rawId : '$awayId@$homeId:$startsAt',
            homeId: homeId,
            awayId: awayId,
            homeTeam: _parseTennisPlayer(home),
            awayTeam: _parseTennisPlayer(away),
            startsAt: startsAt,
            isPre: isPre,
            state: state,
            status: statusType?['shortDetail']?.toString() ?? '',
            home: isPre ? null : setsWon(games1, games2),
            away: isPre ? null : setsWon(games2, games1),
            winner: winner,
          ),
        );
      }
    }
  }
  return out;
}

String _foldName(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

bool _sameSide(CbbGameSide side, String espnId, String espnName) {
  if (side.teamId != null && side.teamId!.isNotEmpty) {
    return side.teamId == espnId;
  }
  return _foldName(side.name) == _foldName(espnName);
}

/// Finds the ESPN scoreboard entry corresponding to an odds-board [game],
/// tolerating reversed home/away sides (e.g. neutral-site matchups).
EspnCbbGame? findEspnGame(CbbGame game, List<EspnCbbGame> espnGames) {
  final tipoff = game.commenceDateTime;
  if (tipoff == null) return null;

  for (final e in espnGames) {
    final sameWay = _sameSide(game.home, e.homeId, e.homeTeam.name) &&
        _sameSide(game.away, e.awayId, e.awayTeam.name);
    final reversed = _sameSide(game.home, e.awayId, e.awayTeam.name) &&
        _sameSide(game.away, e.homeId, e.homeTeam.name);
    if (!sameWay && !reversed) continue;

    final espnStart = DateTime.tryParse(e.startsAt)?.toUtc();
    if (espnStart == null) continue;
    if (espnStart.difference(tipoff).abs() > _maxTipoffDrift) continue;
    return e;
  }
  return null;
}

/// Matches an odds game to an ESPN scoreboard entry, swapping sides back if
/// ESPN and the sportsbooks reversed home/away (e.g. neutral-site games).
CbbLiveScore? findCbbScore(CbbGame game, List<EspnCbbGame> espnGames) {
  final e = findEspnGame(game, espnGames);
  if (e == null || e.isPre) return null;

  final sameWay = _sameSide(game.home, e.homeId, e.homeTeam.name);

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

class CbbLiveScoresService {
  final http.Client _client;
  final bool _ownsClient;

  CbbLiveScoresService({http.Client? client})
      : _client = client ?? LoggingHttpClient.instance,
        _ownsClient = false;

  Future<List<EspnCbbGame>> fetchScoreboard(String slug, String day) async {
    final groups = slug.contains('college') ? '&groups=50' : '';
    final uri = Uri.parse(
      '$_espnScoreboardBase/$slug/scoreboard?dates=$day$groups&limit=500',
    );
    final response = await _client.get(uri).timeout(_requestTimeout);
    if (response.statusCode != 200) {
      throw Exception('Scores: HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    final map = _asMap(decoded);
    if (map == null) return const [];
    if (slug.startsWith('tennis/')) {
      return parseTennisScoreboardEvents(map, day);
    }
    return parseEspnScoreboardEvents(map);
  }

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
