import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/college_basketball.dart';
import 'package:frontend/services/cbb_live_scores_service.dart';

CbbGame _game({
  String id = 'g1',
  String commenceTime = '2026-12-02T00:00:00Z',
  String? homeId = '2132',
  String? awayId = '61',
}) {
  return CbbGame(
    id: id,
    commenceTime: commenceTime,
    home: CbbGameSide(name: 'Home Team', teamId: homeId),
    away: CbbGameSide(name: 'Away Team', teamId: awayId),
    bestMoneyline: const CbbBestMoneyline(),
    books: const [],
  );
}

void main() {
  group('scoreboardSlug & espnDay', () {
    test('maps sport keys to ESPN slugs', () {
      expect(
        scoreboardSlug('basketball_ncaab'),
        'basketball/mens-college-basketball',
      );
      expect(
        scoreboardSlug('basketball_wncaab'),
        'basketball/womens-college-basketball',
      );
      expect(scoreboardSlug('basketball_nba'), 'basketball/nba');
      expect(scoreboardSlug('americanfootball_nfl'), 'football/nfl');
      expect(scoreboardSlug('tennis_atp'), 'tennis/atp');
      expect(scoreboardSlug('tennis_wta'), 'tennis/wta');
    });

    test('converts UTC timestamps to Eastern calendar day across EST/EDT', () {
      // Dec 2 00:00 UTC = Dec 1 19:00 EST -> 20261201
      expect(espnDay('2026-12-02T00:00:00Z'), '20261201');
      // Jul 4 03:00 UTC = Jul 3 23:00 EDT -> 20260703
      expect(espnDay('2026-07-04T03:00:00Z'), '20260703');
      // Jul 4 04:00 UTC = Jul 4 00:00 EDT -> 20260704
      expect(espnDay('2026-07-04T04:00:00Z'), '20260704');
    });
  });

  group('parseEspnScoreboardEvents & findCbbScore', () {
    test('parses live, final, and pre games and swaps reversed neutral-site teams', () {
      final events = parseEspnScoreboardEvents({
        'events': [
          {
            'date': '2026-12-02T00:00Z',
            'status': {
              'type': {
                'state': 'in',
                'completed': false,
                'shortDetail': '2nd - 05:12',
              },
            },
            'competitions': [
              {
                'date': '2026-12-02T00:00Z',
                'competitors': [
                  {
                    'homeAway': 'home',
                    'score': '64',
                    'team': {'id': '2132'},
                  },
                  {
                    'homeAway': 'away',
                    'score': '59',
                    'team': {'id': '61'},
                  },
                ],
              },
            ],
          },
          {
            'date': '2026-12-02T01:00Z',
            'status': {
              'type': {
                'state': 'post',
                'completed': true,
                'shortDetail': 'Final',
              },
            },
            'competitions': [
              {
                'date': '2026-12-02T01:00Z',
                'competitors': [
                  // Reversed relative to odds game
                  {
                    'homeAway': 'home',
                    'score': '70',
                    'winner': false,
                    'team': {
                      'id': '99',
                      'displayName': 'Florida Gators',
                      'shortDisplayName': 'Florida',
                      'logo': 'https://example.com/florida.png',
                    },
                    'records': [
                      {'type': 'home', 'summary': '5-1'},
                      {'type': 'total', 'summary': '7-3'},
                    ],
                  },
                  {
                    'homeAway': 'away',
                    'score': '82',
                    'winner': true,
                    'team': {
                      'id': '88',
                      'displayName': 'Auburn Tigers',
                      'shortDisplayName': 'Auburn',
                    },
                    'records': [
                      {'type': 'total', 'summary': '9-1'},
                    ],
                  },
                ],
              },
            ],
          },
          {
            'id': 'evt-pre',
            'date': '2026-12-02T02:00Z',
            'status': {
              'type': {'state': 'pre', 'completed': false, 'shortDetail': ''},
            },
            'competitions': [
              {
                'date': '2026-12-02T02:00Z',
                'competitors': [
                  {
                    'homeAway': 'home',
                    'score': '0',
                    'team': {'id': '300', 'shortDisplayName': 'Team A'},
                  },
                  {
                    'homeAway': 'away',
                    'score': '0',
                    'team': {'id': '301', 'shortDisplayName': 'Team B'},
                  },
                ],
              },
            ],
          },
        ],
      });

      expect(events, hasLength(3));
      expect(events[1].homeTeam.name, 'Florida Gators');
      expect(events[1].homeTeam.shortName, 'Florida');
      expect(events[1].homeTeam.logo, 'https://example.com/florida.png');
      expect(events[1].homeTeam.record, '7-3');
      expect(events[1].awayTeam.record, '9-1');
      expect(events[2].id, 'evt-pre');

      final liveScore = findCbbScore(
        _game(commenceTime: '2026-12-02T00:00:00Z', homeId: '2132', awayId: '61'),
        events,
      );
      expect(liveScore, isNotNull);
      expect(liveScore!.state, CbbLiveState.live);
      expect(liveScore.status, '2nd - 05:12');
      expect(liveScore.home, 64);
      expect(liveScore.away, 59);

      // Odds listed 88 as home and 99 as away (reversed vs ESPN)
      final reversedScore = findCbbScore(
        _game(
          id: 'g2',
          commenceTime: '2026-12-02T01:00:00Z',
          homeId: '88',
          awayId: '99',
        ),
        events,
      );
      expect(reversedScore, isNotNull);
      expect(reversedScore!.state, CbbLiveState.finalState);
      expect(reversedScore.home, 82);
      expect(reversedScore.away, 70);
      expect(reversedScore.winner, CbbSide.home);

      // findEspnGame returns pre-game matches even though findCbbScore ignores them
      final preGame = findEspnGame(
        _game(
          id: 'g3',
          commenceTime: '2026-12-02T02:00:00Z',
          homeId: '300',
          awayId: '301',
        ),
        events,
      );
      expect(preGame, isNotNull);
      expect(preGame!.id, 'evt-pre');
      expect(preGame.isPre, isTrue);

      // Pre-game returns null from findCbbScore
      expect(
        findCbbScore(
          _game(
            id: 'g3',
            commenceTime: '2026-12-02T02:00:00Z',
            homeId: '300',
            awayId: '301',
          ),
          events,
        ),
        isNull,
      );

      // Tipoff drift > 6 hours rejects match
      expect(
        findCbbScore(
          _game(
            id: 'g4',
            commenceTime: '2026-12-03T00:00:00Z',
            homeId: '2132',
            awayId: '61',
          ),
          events,
        ),
        isNull,
      );
    });
  });

  group('recentEspnDays & formatEspnDay', () {
    test('generates US Eastern dates across month boundary', () {
      // Dec 2 03:00 UTC = Dec 1 22:00 EST -> starts at 20261201, steps back to Nov 30
      final days = recentEspnDays(3, DateTime.utc(2026, 12, 2, 3, 0));
      expect(days, ['20261201', '20261130', '20261129']);
    });

    test('formats YYYYMMDD strings for display without local TZ shift', () {
      expect(formatEspnDay('20261206'), 'Sun, Dec 6');
      expect(formatEspnDay('20261201'), 'Tue, Dec 1');
      expect(formatEspnDay('invalid'), 'invalid');
    });

    test('upcomingEspnDays generates today and next Eastern days', () {
      final days = upcomingEspnDays(3, DateTime.utc(2026, 12, 2, 3, 0));
      expect(days, ['20261201', '20261202', '20261203']);
    });
  });

  group('Tennis scoreboard parsing & name fallback', () {
    test('parseTennisScoreboardEvents parses singles sets won', () {
      final data = {
        'events': [
          {
            'groupings': [
              {
                'grouping': {'displayName': "Men's Singles"},
                'competitions': [
                  {
                    'id': 't-comp-1',
                    'date': '2026-12-02T18:00:00Z',
                    'status': {
                      'type': {
                        'state': 'post',
                        'completed': true,
                        'shortDetail': 'Final',
                      },
                    },
                    'competitors': [
                      {
                        'id': 'p1',
                        'homeAway': 'home',
                        'winner': true,
                        'athlete': {
                          'displayName': 'Carlos Alcaraz',
                          'lastName': 'Alcaraz',
                        },
                        'linescores': [
                          {'value': 6},
                          {'value': 6},
                        ],
                      },
                      {
                        'id': 'p2',
                        'homeAway': 'away',
                        'winner': false,
                        'athlete': {
                          'displayName': 'Unranked Challenger',
                          'lastName': 'Challenger',
                        },
                        'linescores': [
                          {'value': 3},
                          {'value': 4},
                        ],
                      },
                    ],
                  },
                ],
              },
            ],
          },
        ],
      };

      final parsed = parseTennisScoreboardEvents(data, '20261202');
      expect(parsed, hasLength(1));
      expect(parsed.first.home, 2);
      expect(parsed.first.away, 0);
      expect(parsed.first.winner, CbbSide.home);

      // Unranked player (teamId == null) matches by folded name
      const game = CbbGame(
        id: 'tg1',
        commenceTime: '2026-12-02T18:00:00Z',
        home: CbbGameSide(name: 'Carlos Alcaraz', teamId: 'p1'),
        away: CbbGameSide(name: 'Unranked Challenger', teamId: null),
        bestMoneyline: CbbBestMoneyline(),
        books: [],
      );
      final score = findCbbScore(game, parsed);
      expect(score, isNotNull);
      expect(score!.home, 2);
      expect(score.away, 0);
    });
  });
}
