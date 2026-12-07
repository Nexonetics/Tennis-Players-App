/**
 * Moneyline alerts on College Odds teams (backend: /odds-alerts). A signed-in user picks
 * teams and a price; the backend emails them when the daily odds reach it.
 */
import { authRequest } from './auth';

export type AlertLeague = 'men' | 'women';

export interface OddsAlert {
  id: number;
  league: AlertLeague;
  team_id: string;
  team_name: string;
  /** American odds: 100 is +100, -120 is -120. */
  min_moneyline: number;
  created_at: string;
  last_notified_at: string | null;
}

export interface OddsAlertsCreated {
  alerts: OddsAlert[];
  /** Games that already matched and were emailed just now. */
  emailed_games: number;
  /** False until the server has email credentials. */
  email_enabled: boolean;
}

export const listOddsAlerts = () => authRequest<OddsAlert[]>('/odds-alerts');

export const createOddsAlerts = (league: AlertLeague, teamIds: string[], minMoneyline: number) =>
  authRequest<OddsAlertsCreated>('/odds-alerts', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ league, team_ids: teamIds, min_moneyline: minMoneyline }),
  });

export const deleteOddsAlert = (id: number) => authRequest<void>(`/odds-alerts/${id}`, { method: 'DELETE' });

/** "+150", "150" or "-120" -> the number; null unless it's a real moneyline (100 or more either way). */
export function parseMoneyline(input: string): number | null {
  const match = input.replace(/\s+/g, '').match(/^([+-]?)(\d{3,6})$/);
  if (!match) return null;
  const value = Number(match[2]) * (match[1] === '-' ? -1 : 1);
  return Math.abs(value) >= 100 && Math.abs(value) <= 100_000 ? value : null;
}

const toDecimal = (price: number) => (price > 0 ? 1 + price / 100 : 1 + 100 / -price);

/** Same rule as the backend: does `price` pay at least as well as `minimum`? */
export const priceMeets = (price: number, minimum: number) => toDecimal(price) >= toDecimal(minimum) - 1e-9;
