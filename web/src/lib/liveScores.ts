/**
 * Live and recent scores from ESPN's public scoreboard API.
 *
 * The site is a static export, so this runs in the browser. ESPN's scoreboard
 * endpoints need no key and send `Access-Control-Allow-Origin: *`. The college
 * basketball scraper already uses the same API for team records.
 *
 * ESPN has no table tennis feed, so that sport is not covered here.
 */
import type { Sport } from '@/lib/sports';

const ESPN_SCOREBOARD_BASE = 'https://site.api.espn.com/apis/site/v2/sports';

/** Finished games older than this drop out of "latest results". */
const RESULTS_WINDOW_MS = 4 * 24 * 60 * 60 * 1000;
/** Only games starting within this window show under "coming up". */
const UPCOMING_WINDOW_MS = 24 * 60 * 60 * 1000;
/** A scoreboard whose day is older than this is off-season or between matchdays. */
const CURRENT_DAY_MS = 36 * 60 * 60 * 1000;

export type GameState = 'live' | 'final' | 'upcoming';

/** Sports that have a score feed. */
export type ScoreSport = Extract<Sport, 'Tennis' | 'Football' | 'Basketball'>;
export const SCORE_SPORTS: ScoreSport[] = ['Tennis', 'Football', 'Basketball'];

export interface ScoreSide {
  name: string;
  fullName: string;
  /** Team logo, or the player's country flag in tennis. */
  logo?: string;
  /** Team sports: the score. Absent before kick-off. */
  score?: string;
  /** Tennis: games won in each set. */
  sets?: number[];
  winner: boolean;
}

export interface ScoreGame {
  id: string;
  sport: ScoreSport;
  /** Competition: "NBA", "Premier League", "WTA". */
  league: string;
  /** Tennis tournament name. */
  event?: string;
  /** Tennis round, e.g. "Quarterfinal". */
  round?: string;
  state: GameState;
  /** ESPN's short status: "Q3 - 4:12", "67'", "HT", "Final". */
  status: string;
  /** ISO start time. */
  startsAt: string;
  /** False when the start time is a placeholder (common in tennis orders of play). */
  timeKnown: boolean;
  sides: [ScoreSide, ScoreSide];
  /** True when a live score differs from the previous refresh. Set by useLiveScores. */
  scoreChanged?: boolean;
}

export interface ScoreSource {
  sport: ScoreSport;
  /** ESPN path: "{sport}/{league}". */
  path: string;
  label: string;
}

/** Leagues to poll. Off-season leagues cost one small request and return nothing recent. */
export const SCORE_SOURCES: ScoreSource[] = [
  { sport: 'Tennis', path: 'tennis/atp', label: 'ATP' },
  { sport: 'Tennis', path: 'tennis/wta', label: 'WTA' },
  { sport: 'Football', path: 'soccer/fifa.world', label: 'World Cup' },
  { sport: 'Football', path: 'soccer/uefa.champions', label: 'Champions League' },
  { sport: 'Football', path: 'soccer/eng.1', label: 'Premier League' },
  { sport: 'Football', path: 'soccer/esp.1', label: 'LaLiga' },
  { sport: 'Football', path: 'soccer/ita.1', label: 'Serie A' },
  { sport: 'Football', path: 'soccer/ger.1', label: 'Bundesliga' },
  { sport: 'Football', path: 'soccer/fra.1', label: 'Ligue 1' },
  { sport: 'Football', path: 'soccer/usa.1', label: 'MLS' },
  { sport: 'Basketball', path: 'basketball/nba', label: 'NBA' },
  { sport: 'Basketball', path: 'basketball/wnba', label: 'WNBA' },
  { sport: 'Basketball', path: 'basketball/mens-college-basketball', label: 'NCAA Men' },
  { sport: 'Basketball', path: 'basketball/womens-college-basketball', label: 'NCAA Women' },
];

// --- ESPN response shapes (only the fields read here; everything optional) ---

interface EspnStatus {
  type?: { state?: string; completed?: boolean; shortDetail?: string; detail?: string };
}

interface EspnCompetitor {
  homeAway?: string;
  order?: number;
  winner?: boolean;
  score?: string | { displayValue?: string };
  linescores?: { value?: number }[];
  team?: { displayName?: string; shortDisplayName?: string; logo?: string };
  athlete?: { displayName?: string; shortName?: string; flag?: { href?: string } };
}

interface EspnCompetition {
  id?: string;
  date?: string;
  timeValid?: boolean;
  status?: EspnStatus;
  round?: { displayName?: string };
  competitors?: EspnCompetitor[];
}

interface EspnEvent {
  id?: string;
  name?: string;
  date?: string;
  status?: EspnStatus;
  competitions?: EspnCompetition[];
  groupings?: { grouping?: { displayName?: string; slug?: string }; competitions?: EspnCompetition[] }[];
}

interface EspnScoreboard {
  day?: { date?: string };
  events?: EspnEvent[];
}

// --- Parsing ---

function toState(status: EspnStatus | undefined): GameState | null {
  const type = status?.type;
  if (type?.state === 'in') return 'live';
  if (type?.state === 'pre') return 'upcoming';
  if (type?.state === 'post' && type.completed) return 'final';
  return null; // postponed, cancelled, abandoned
}

/** ESPN serves 500px logos; its resizer returns a ~2KB version for the small badge. */
export function smallLogoUrl(url: string | undefined, size = 40): string | undefined {
  if (!url) return undefined;
  const match = /^https:\/\/a\.espncdn\.com(\/i\/.+\.png)$/.exec(url);
  return match ? `https://a.espncdn.com/combiner/i?img=${match[1]}&w=${size}&h=${size}` : url;
}

function scoreOf(c: EspnCompetitor): string | undefined {
  const raw = typeof c.score === 'object' ? c.score?.displayValue : c.score;
  return raw === undefined || raw === '' ? undefined : String(raw);
}

function parseTeamEvent(event: EspnEvent, source: ScoreSource): ScoreGame | null {
  const comp = event.competitions?.[0];
  const state = toState(comp?.status ?? event.status);
  const competitors = comp?.competitors ?? [];
  if (!comp || !state || competitors.length !== 2) return null;

  // Football lists the home side first, US basketball the away side.
  const homeFirst = source.sport === 'Football';
  const ordered = [...competitors].sort((a, b) => {
    const rank = (c: EspnCompetitor) => ((c.homeAway === 'home') === homeFirst ? 0 : 1);
    return rank(a) - rank(b);
  });

  const sides = ordered.map((c): ScoreSide => {
    const name = c.team?.shortDisplayName || c.team?.displayName || 'TBD';
    return {
      name,
      fullName: c.team?.displayName || name,
      logo: smallLogoUrl(c.team?.logo),
      score: state === 'upcoming' ? undefined : scoreOf(c),
      winner: c.winner === true,
    };
  });

  return {
    id: `${source.path}:${event.id ?? comp.id}`,
    sport: source.sport,
    league: source.label,
    state,
    status: (comp.status ?? event.status)?.type?.shortDetail || '',
    startsAt: comp.date || event.date || '',
    timeKnown: comp.timeValid !== false,
    sides: [sides[0], sides[1]],
  };
}

/** Tennis events are tournaments; each draw (grouping) holds the individual matches. */
function parseTennisEvent(event: EspnEvent, source: ScoreSource): ScoreGame[] {
  const games: ScoreGame[] = [];
  for (const group of event.groupings ?? []) {
    // Singles only: doubles rows are long and the singles draw is what people follow.
    if (!/singles/i.test(group.grouping?.slug ?? group.grouping?.displayName ?? '')) continue;

    for (const comp of group.competitions ?? []) {
      const state = toState(comp.status);
      const competitors = [...(comp.competitors ?? [])].sort((a, b) => (a.order ?? 0) - (b.order ?? 0));
      if (!state || competitors.length !== 2) continue;
      if (competitors.some((c) => !c.athlete?.displayName || c.athlete.displayName === 'TBD')) continue;

      const sides = competitors.map((c): ScoreSide => {
        const fullName = c.athlete?.displayName ?? '';
        return {
          name: c.athlete?.shortName || fullName,
          fullName,
          logo: smallLogoUrl(c.athlete?.flag?.href),
          sets: state === 'upcoming' ? undefined : (c.linescores ?? []).map((l) => Math.round(l.value ?? 0)),
          winner: c.winner === true,
        };
      });

      games.push({
        id: `${source.path}:${comp.id ?? `${event.id}-${games.length}`}`,
        sport: source.sport,
        league: source.label,
        event: event.name,
        round: comp.round?.displayName,
        state,
        status: comp.status?.type?.shortDetail || '',
        startsAt: comp.date || event.date || '',
        timeKnown: comp.timeValid !== false,
        sides: [sides[0], sides[1]],
      });
    }
  }
  return games;
}

function parseScoreboard(board: EspnScoreboard, source: ScoreSource): ScoreGame[] {
  const events = board.events ?? [];
  if (source.sport === 'Tennis') return events.flatMap((e) => parseTennisEvent(e, source));
  return events.map((e) => parseTeamEvent(e, source)).filter((g): g is ScoreGame => g !== null);
}

/** Live games always count; results and fixtures only near the present. */
function isCurrent(game: ScoreGame, now: number): boolean {
  if (game.state === 'live') return true;
  const start = Date.parse(game.startsAt);
  if (Number.isNaN(start)) return false;
  if (game.state === 'final') return now - start <= RESULTS_WINDOW_MS;
  return start - now <= UPCOMING_WINDOW_MS;
}

/** "2026-11-30" -> "20261129" (ESPN's `dates` format), or null if unparseable. */
function previousDay(day: string | undefined): string | null {
  const ms = day ? Date.parse(`${day}T00:00:00Z`) : NaN;
  if (Number.isNaN(ms)) return null;
  return new Date(ms - 24 * 60 * 60 * 1000).toISOString().slice(0, 10).replace(/-/g, '');
}

// --- Fetching ---

async function getScoreboard(source: ScoreSource, signal: AbortSignal, date?: string): Promise<EspnScoreboard> {
  const query = date ? `?dates=${date}` : '';
  // Keep this a CORS "simple" request: ESPN answers preflights with 403, and
  // `cache: 'no-store'` / 'no-cache' would add Cache-Control headers that force one.
  // ESPN sends `max-age=4`, so the default cache mode still fetches fresh scores.
  const res = await fetch(`${ESPN_SCOREBOARD_BASE}/${source.path}/scoreboard${query}`, { signal });
  if (!res.ok) throw new Error(`${source.label} scores: HTTP ${res.status}`);
  return res.json();
}

/** Current games for one league: live, finished in the last few days, and starting soon. */
export async function fetchLeagueScores(source: ScoreSource, signal: AbortSignal): Promise<ScoreGame[]> {
  const board = await getScoreboard(source, signal);
  const now = Date.now();
  let games = parseScoreboard(board, source);

  // ESPN's default scoreboard is one day. Once it rolls over to a slate that hasn't
  // finished, the latest results are on the day before, so fetch that day as well.
  // Tennis boards cover the whole tournament, and an old day means there is nothing current.
  const day = board.day?.date;
  const dayIsCurrent = day !== undefined && now - Date.parse(`${day}T12:00:00Z`) <= CURRENT_DAY_MS;
  const hasResults = games.some((g) => g.state === 'final' && isCurrent(g, now));
  const prev = previousDay(day);
  if (source.sport !== 'Tennis' && dayIsCurrent && !hasResults && prev) {
    try {
      const earlier = parseScoreboard(await getScoreboard(source, signal, prev), source);
      const seen = new Set(games.map((g) => g.id));
      games = games.concat(earlier.filter((g) => !seen.has(g.id)));
    } catch (err) {
      if (signal.aborted) throw err;
      // Today's games are still worth showing without yesterday's results.
    }
  }

  return games.filter((g) => isCurrent(g, now));
}

/** Live first (longest-running first), then newest results, then soonest fixtures. */
export function sortGames(games: ScoreGame[]): ScoreGame[] {
  const order: Record<GameState, number> = { live: 0, final: 1, upcoming: 2 };
  return [...games].sort((a, b) => {
    if (a.state !== b.state) return order[a.state] - order[b.state];
    const diff = Date.parse(a.startsAt) - Date.parse(b.startsAt);
    return a.state === 'final' ? -diff : diff;
  });
}

/** Changes whenever the visible score changes. */
export function scoreSignature(game: ScoreGame): string {
  return game.sides.map((s) => s.score ?? (s.sets ?? []).join('-')).join('|');
}
