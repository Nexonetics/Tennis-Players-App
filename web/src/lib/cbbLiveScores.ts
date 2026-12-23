/**
 * Live and final scores for the College Odds game cards, from ESPN's public
 * scoreboard (no key, `Access-Control-Allow-Origin: *`).
 *
 * Odds games are matched to ESPN games by team id: the odds scraper already
 * resolves every Odds API team to its ESPN team id (CbbGameSide.team_id).
 */
import type { CbbGame, CbbGameSide } from '@/types';

const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports';

/** An ESPN game this far from the odds tip-off time is a different meeting of the same teams. */
const MAX_TIPOFF_DRIFT_MS = 6 * 60 * 60 * 1000;

export type CbbLiveState = 'live' | 'final' | 'off';

export interface CbbLiveScore {
  /** live: in progress; final: finished; off: postponed, cancelled, suspended. */
  state: CbbLiveState;
  /** ESPN's short status: "2nd - 12:34", "Halftime", "Final", "Final/OT", "Postponed". */
  status: string;
  home: number | null;
  away: number | null;
  winner: 'home' | 'away' | null;
  /** True when the score differs from the previous refresh. Set by useCbbLiveScores. */
  changed?: boolean;
}

/** A team as ESPN lists it on the scoreboard; used for games that aren't on the odds board. */
export interface EspnCbbTeam {
  /** "Florida Gators" */
  name: string;
  /** "Florida" */
  shortName: string;
  logo: string | null;
  /** Overall record including this game, e.g. "8-2". */
  record: string | null;
}

/** One ESPN game, reduced to what the cards need. */
export interface EspnCbbGame {
  /** ESPN event id. */
  id: string;
  homeId: string;
  awayId: string;
  homeTeam: EspnCbbTeam;
  awayTeam: EspnCbbTeam;
  startsAt: string;
  state: 'pre' | CbbLiveState;
  status: string;
  home: number | null;
  away: number | null;
  winner: 'home' | 'away' | null;
}

/** ESPN scoreboard path ("sport/league") for each league on the odds pages. */
export type CbbScoreboardSlug =
  | 'basketball/mens-college-basketball'
  | 'basketball/womens-college-basketball'
  | 'basketball/nba'
  | 'football/nfl'
  | 'tennis/atp'
  | 'tennis/wta';

const SCOREBOARD_SLUGS: Record<string, CbbScoreboardSlug> = {
  basketball_wncaab: 'basketball/womens-college-basketball',
  basketball_nba: 'basketball/nba',
  americanfootball_nfl: 'football/nfl',
  tennis_atp: 'tennis/atp',
  tennis_wta: 'tennis/wta',
};

export function scoreboardSlug(oddsSportKey: string): CbbScoreboardSlug {
  return SCOREBOARD_SLUGS[oddsSportKey] ?? 'basketball/mens-college-basketball';
}

// ESPN files college games under their US Eastern calendar day.
const easternDay = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'America/New_York',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

/** "2026-12-02T00:00:00Z" -> "20261201" (7pm ET on Dec 1), ESPN's `dates` format. */
export function espnDay(iso: string): string {
  return easternDay.format(new Date(iso)).replace(/-/g, '');
}

/** The last `count` Eastern days, newest first: ["20261207", "20261206", ...]. */
export function recentEspnDays(count: number, now: number): string[] {
  const today = espnDay(new Date(now).toISOString());
  const year = Number(today.slice(0, 4));
  const month = Number(today.slice(4, 6)) - 1;
  const day = Number(today.slice(6, 8));
  // Calendar arithmetic in UTC, so DST changes can't skip or repeat a day.
  return Array.from({ length: count }, (_, i) =>
    new Date(Date.UTC(year, month, day - i)).toISOString().slice(0, 10).replace(/-/g, ''),
  );
}

/** Today and the next `count - 1` Eastern days, oldest first: ["20261207", "20261208", ...]. */
export function upcomingEspnDays(count: number, now: number): string[] {
  const today = espnDay(new Date(now).toISOString());
  const year = Number(today.slice(0, 4));
  const month = Number(today.slice(4, 6)) - 1;
  const day = Number(today.slice(6, 8));
  return Array.from({ length: count }, (_, i) =>
    new Date(Date.UTC(year, month, day + i)).toISOString().slice(0, 10).replace(/-/g, ''),
  );
}

/** "20261206" -> "Sun, Dec 6". */
export function formatEspnDay(day: string): string {
  const date = new Date(Date.UTC(Number(day.slice(0, 4)), Number(day.slice(4, 6)) - 1, Number(day.slice(6, 8)), 12));
  return date.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric', timeZone: 'UTC' });
}

// --- ESPN response shape (only the fields read here) ---

interface EspnCompetitor {
  homeAway?: string;
  score?: string;
  winner?: boolean;
  team?: { id?: string; displayName?: string; shortDisplayName?: string; logo?: string };
  records?: { type?: string; summary?: string }[];
}

interface EspnEvent {
  id?: string;
  date?: string;
  status?: { type?: { state?: string; completed?: boolean; shortDetail?: string } };
  competitions?: { date?: string; competitors?: EspnCompetitor[] }[];
}

interface EspnTennisCompetitor {
  id?: string;
  homeAway?: string;
  winner?: boolean;
  athlete?: { displayName?: string; lastName?: string; flag?: string | { href?: string } };
  linescores?: { value?: number }[];
}

interface EspnTennisEvent {
  groupings?: {
    grouping?: { displayName?: string };
    competitions?: {
      id?: string;
      date?: string;
      status?: EspnEvent['status'];
      competitors?: EspnTennisCompetitor[];
    }[];
  }[];
}

function gameState(type: { state?: string; completed?: boolean } | undefined): EspnCbbGame['state'] {
  return type?.state === 'in' ? 'live' : type?.state === 'pre' ? 'pre' : type?.completed ? 'final' : 'off';
}

function parseTennisPlayer(c: EspnTennisCompetitor): EspnCbbTeam {
  const name = c.athlete?.displayName || '';
  const flag = c.athlete?.flag;
  return {
    name,
    shortName: c.athlete?.lastName || name,
    logo: (typeof flag === 'string' ? flag : flag?.href) || null,
    record: null,
  };
}

/** Tennis scoreboard: tournaments -> singles draws -> matches. Score = sets won (current set excluded). */
function parseTennisEvents(events: EspnTennisEvent[], day: string): EspnCbbGame[] {
  const games: EspnCbbGame[] = [];
  for (const event of events) {
    for (const group of event.groupings ?? []) {
      if (!group.grouping?.displayName?.includes('Singles')) continue;
      for (const comp of group.competitions ?? []) {
        const home = comp.competitors?.find((c) => c.homeAway === 'home');
        const away = comp.competitors?.find((c) => c.homeAway === 'away');
        // The scoreboard returns a whole tournament; keep this Eastern day's matches.
        if (!home?.id || !away?.id || !comp.date || espnDay(comp.date) !== day) continue;
        const state = gameState(comp.status?.type);
        const games1 = (home.linescores ?? []).map((l) => l.value ?? 0);
        const games2 = (away.linescores ?? []).map((l) => l.value ?? 0);
        const doneSets = state === 'live' ? games1.length - 1 : games1.length;
        const setsWon = (mine: number[], theirs: number[]) =>
          mine.slice(0, Math.max(doneSets, 0)).filter((g, i) => g > (theirs[i] ?? 0)).length;
        games.push({
          id: comp.id || `${away.id}@${home.id}:${comp.date}`,
          homeId: home.id,
          awayId: away.id,
          homeTeam: parseTennisPlayer(home),
          awayTeam: parseTennisPlayer(away),
          startsAt: comp.date,
          state,
          status: comp.status?.type?.shortDetail || '',
          home: state === 'pre' ? null : setsWon(games1, games2),
          away: state === 'pre' ? null : setsWon(games2, games1),
          winner: home.winner ? 'home' : away.winner ? 'away' : null,
        });
      }
    }
  }
  return games;
}

function toNumber(score: string | undefined): number | null {
  const n = score === undefined || score === '' ? NaN : Number(score);
  return Number.isFinite(n) ? n : null;
}

function parseTeam(c: EspnCompetitor): EspnCbbTeam {
  const name = c.team?.displayName || c.team?.shortDisplayName || '';
  return {
    name,
    shortName: c.team?.shortDisplayName || name,
    logo: c.team?.logo || null,
    record: c.records?.find((r) => r.type === 'total')?.summary || null,
  };
}

function parseEvent(event: EspnEvent): EspnCbbGame | null {
  const comp = event.competitions?.[0];
  const home = comp?.competitors?.find((c) => c.homeAway === 'home');
  const away = comp?.competitors?.find((c) => c.homeAway === 'away');
  if (!home?.team?.id || !away?.team?.id) return null;

  const type = event.status?.type;
  const state = gameState(type);
  const startsAt = comp?.date || event.date || '';

  return {
    id: event.id || `${away.team.id}@${home.team.id}:${startsAt}`,
    homeId: home.team.id,
    awayId: away.team.id,
    homeTeam: parseTeam(home),
    awayTeam: parseTeam(away),
    startsAt,
    state,
    status: type?.shortDetail || '',
    home: state === 'pre' ? null : toNumber(home.score),
    away: state === 'pre' ? null : toNumber(away.score),
    winner: home.winner ? 'home' : away.winner ? 'away' : null,
  };
}

/**
 * Every Division I game ESPN has on one Eastern day. `groups=50` is Division I;
 * without it ESPN returns only featured (mostly ranked) games.
 *
 * No cache option on purpose: ESPN answers CORS preflights with 403, and
 * `cache: 'no-store'` adds headers that force one. ESPN sends `max-age=4`.
 */
export async function fetchCbbScoreboard(
  slug: CbbScoreboardSlug,
  day: string,
  signal: AbortSignal,
): Promise<EspnCbbGame[]> {
  // groups=50 (Division I) is college-only; pro leagues list every game without it.
  const groups = slug.includes('college') ? '&groups=50' : '';
  const res = await fetch(`${ESPN_SCOREBOARD}/${slug}/scoreboard?dates=${day}${groups}&limit=500`, { signal });
  if (!res.ok) throw new Error(`Scores: HTTP ${res.status}`);
  const data: { events?: EspnEvent[] } = await res.json();
  if (slug.startsWith('tennis/')) return parseTennisEvents((data.events ?? []) as EspnTennisEvent[], day);
  return (data.events ?? []).map(parseEvent).filter((g): g is EspnCbbGame => g !== null);
}

/**
 * The ESPN game for an odds game (same two teams, close tip-off), or null.
 * Neutral-site games can list home/away the other way round from the
 * sportsbooks, so a reversed match is accepted.
 */
const foldName = (name: string) =>
  name.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z]/g, '');

/** By ESPN id when the side has one; by name otherwise (unranked tennis players). */
function sameSide(side: CbbGameSide, espnId: string, espnName: string): boolean {
  return side.team_id ? side.team_id === espnId : foldName(side.name) === foldName(espnName);
}

export function findEspnGame(game: CbbGame, espnGames: EspnCbbGame[]): EspnCbbGame | null {
  const tipoff = Date.parse(game.commence_time);

  for (const e of espnGames) {
    const sameWay = sameSide(game.home, e.homeId, e.homeTeam.name) && sameSide(game.away, e.awayId, e.awayTeam.name);
    const reversed = sameSide(game.home, e.awayId, e.awayTeam.name) && sameSide(game.away, e.homeId, e.homeTeam.name);
    if (!sameWay && !reversed) continue;
    if (Math.abs(Date.parse(e.startsAt) - tipoff) > MAX_TIPOFF_DRIFT_MS) continue;
    return e;
  }
  return null;
}

/**
 * The ESPN score for an odds game, or null if ESPN has none yet (not started,
 * or no match). A reversed home/away match has its scores swapped back.
 */
export function findScore(game: CbbGame, espnGames: EspnCbbGame[]): CbbLiveScore | null {
  const e = findEspnGame(game, espnGames);
  if (!e || e.state === 'pre') return null;

  const sameWay = sameSide(game.home, e.homeId, e.homeTeam.name);
  const flip = (side: 'home' | 'away' | null) => (side === null ? null : side === 'home' ? 'away' : 'home');
  return {
    state: e.state,
    status: e.status,
    home: sameWay ? e.home : e.away,
    away: sameWay ? e.away : e.home,
    winner: sameWay ? e.winner : flip(e.winner),
  };
}
