/**
 * Live and final scores for the College Odds game cards, from ESPN's public
 * scoreboard (no key, `Access-Control-Allow-Origin: *`).
 *
 * Odds games are matched to ESPN games by team id: the odds scraper already
 * resolves every Odds API team to its ESPN team id (CbbGameSide.team_id).
 */
import type { CbbGame } from '@/types';

const ESPN_SCOREBOARD = 'https://site.api.espn.com/apis/site/v2/sports/basketball';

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

/** One ESPN game, reduced to what the cards need. */
export interface EspnCbbGame {
  homeId: string;
  awayId: string;
  startsAt: string;
  state: 'pre' | CbbLiveState;
  status: string;
  home: number | null;
  away: number | null;
  winner: 'home' | 'away' | null;
}

export type CbbScoreboardSlug = 'mens-college-basketball' | 'womens-college-basketball';

export function scoreboardSlug(oddsSportKey: string): CbbScoreboardSlug {
  return oddsSportKey === 'basketball_wncaab' ? 'womens-college-basketball' : 'mens-college-basketball';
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

// --- ESPN response shape (only the fields read here) ---

interface EspnCompetitor {
  homeAway?: string;
  score?: string;
  winner?: boolean;
  team?: { id?: string };
}

interface EspnEvent {
  date?: string;
  status?: { type?: { state?: string; completed?: boolean; shortDetail?: string } };
  competitions?: { date?: string; competitors?: EspnCompetitor[] }[];
}

function toNumber(score: string | undefined): number | null {
  const n = score === undefined || score === '' ? NaN : Number(score);
  return Number.isFinite(n) ? n : null;
}

function parseEvent(event: EspnEvent): EspnCbbGame | null {
  const comp = event.competitions?.[0];
  const home = comp?.competitors?.find((c) => c.homeAway === 'home');
  const away = comp?.competitors?.find((c) => c.homeAway === 'away');
  if (!home?.team?.id || !away?.team?.id) return null;

  const type = event.status?.type;
  const state: EspnCbbGame['state'] =
    type?.state === 'in' ? 'live' : type?.state === 'pre' ? 'pre' : type?.completed ? 'final' : 'off';

  return {
    homeId: home.team.id,
    awayId: away.team.id,
    startsAt: comp?.date || event.date || '',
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
  const res = await fetch(`${ESPN_SCOREBOARD}/${slug}/scoreboard?dates=${day}&groups=50&limit=500`, { signal });
  if (!res.ok) throw new Error(`College basketball scores: HTTP ${res.status}`);
  const data: { events?: EspnEvent[] } = await res.json();
  return (data.events ?? []).map(parseEvent).filter((g): g is EspnCbbGame => g !== null);
}

/**
 * The ESPN score for an odds game, or null if ESPN has none yet (not started,
 * or no match). Neutral-site games can list home/away the other way round from
 * the sportsbooks, so a reversed match is accepted and its scores swapped back.
 */
export function findScore(game: CbbGame, espnGames: EspnCbbGame[]): CbbLiveScore | null {
  const homeId = game.home.team_id;
  const awayId = game.away.team_id;
  if (!homeId || !awayId) return null;
  const tipoff = Date.parse(game.commence_time);

  for (const e of espnGames) {
    const sameWay = e.homeId === homeId && e.awayId === awayId;
    const reversed = e.homeId === awayId && e.awayId === homeId;
    if (!sameWay && !reversed) continue;
    if (Math.abs(Date.parse(e.startsAt) - tipoff) > MAX_TIPOFF_DRIFT_MS) continue;
    if (e.state === 'pre') return null;

    const flip = (side: 'home' | 'away' | null) => (side === null ? null : side === 'home' ? 'away' : 'home');
    return {
      state: e.state,
      status: e.status,
      home: sameWay ? e.home : e.away,
      away: sameWay ? e.away : e.home,
      winner: sameWay ? e.winner : flip(e.winner),
    };
  }
  return null;
}
