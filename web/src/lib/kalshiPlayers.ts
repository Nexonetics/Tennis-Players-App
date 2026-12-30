import type { UnifiedAthlete } from '@/types';
import type { GenderCategory } from './sports';

/** Finds the player profile behind a name on a Kalshi market; null when we have no confident match. */
export type PlayerLookup = (name: string, gender: GenderCategory) => UnifiedAthlete | null;

/** Whether the player is in our own ATP / WTA data, and so has a details page and can be opened in Compare. */
export const hasProfile = (athlete: UnifiedAthlete) => athlete.id !== '' && !athlete.id.startsWith('k-');

const nameTokens = (name: string) =>
  name
    .normalize('NFKD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .split(/[^a-z0-9]+/)
    .filter(Boolean);

/**
 * Kalshi has no player ids, so match on names within one tour: the exact name, then the same words
 * in another order ("Sasikumar Mukund"), then the same first and last name with extra middle names
 * on Kalshi's side, only when exactly one player fits. Never guesses between spellings.
 */
export function buildPlayerLookup(athletes: UnifiedAthlete[]): PlayerLookup {
  const exact = new Map<string, UnifiedAthlete>();
  const anyOrder = new Map<string, UnifiedAthlete>();
  const byEnds = new Map<string, { athlete: UnifiedAthlete; tokens: string[] }[]>();

  for (const athlete of athletes) {
    const tokens = nameTokens(athlete.name);
    if (tokens.length === 0) continue;
    // Ranked players come first in the list, so the first record wins for the few duplicate names.
    const key = `${athlete.gender}|${tokens.join(' ')}`;
    if (!exact.has(key)) exact.set(key, athlete);
    const sortedKey = `${athlete.gender}|${[...tokens].sort().join(' ')}`;
    if (!anyOrder.has(sortedKey)) anyOrder.set(sortedKey, athlete);
    if (tokens.length >= 2) {
      const endsKey = `${athlete.gender}|${tokens[0]} ${tokens[tokens.length - 1]}`;
      byEnds.set(endsKey, [...(byEnds.get(endsKey) ?? []), { athlete, tokens }]);
    }
  }

  return (name, gender) => {
    const tokens = nameTokens(name);
    if (tokens.length === 0) return null;
    const direct =
      exact.get(`${gender}|${tokens.join(' ')}`) ?? anyOrder.get(`${gender}|${[...tokens].sort().join(' ')}`);
    if (direct) return direct;
    const candidates = (byEnds.get(`${gender}|${tokens[0]} ${tokens[tokens.length - 1]}`) ?? []).filter((c) =>
      c.tokens.every((t) => tokens.includes(t))
    );
    return candidates.length === 1 ? candidates[0].athlete : null;
  };
}

/**
 * The event's own Kalshi page: …/markets/kxitfmatch/bax-vs-matsuda/kxitfmatch-26dec29baxmat. The API's url is only
 * the series page (…/markets/kxitfmatch), which lists other matches. The middle part is just a readable label.
 */
export function kalshiEventUrl(seriesUrl: string, event: string, label: string): string {
  const slug = nameTokens(label).join('-') || 'event';
  return `${seriesUrl.replace(/\/+$/, '')}/${slug}/${encodeURIComponent(event.toLowerCase())}`;
}

/** Men's or women's market, from its series in the Kalshi link (…/kxitfwmatch, …/kxwtadoubles). */
export function marketGender(url: string): GenderCategory {
  return /\/kx(wta|itfw)/i.test(url) ? 'Women' : 'Men';
}

/**
 * Stand-in for a player Kalshi listed after our player file was last refreshed, so the match can still
 * be compared. It has no id, hence no page.
 */
export function unknownPlayer(name: string, gender: GenderCategory): UnifiedAthlete {
  return { id: '', sport: 'Tennis', name, country: 'Unknown', countryCode: 'UNK', ranking: 9999, gender };
}

export const playerHref = (athlete: UnifiedAthlete) =>
  `/player?id=${encodeURIComponent(athlete.id)}&sport=${encodeURIComponent(athlete.sport)}`;
