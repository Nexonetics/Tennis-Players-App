import type { UnifiedAthlete } from '@/types';

export type Slot = 'A' | 'B';

/** Which side wins a stat, or null when it can't be compared / is tied. */
export function better(a: number | null | undefined, b: number | null | undefined, lowerIsBetter = false): Slot | null {
  if (a === null || a === undefined || b === null || b === undefined || a === b) return null;
  return (lowerIsBetter ? a < b : a > b) ? 'A' : 'B';
}

/** A raw source-record field as display text, or null when missing/empty. */
export function extraStr(athlete: UnifiedAthlete, key: string): string | null {
  const v = athlete.extraInfo?.[key];
  if (v === null || v === undefined) return null;
  const s = String(v).trim();
  return s && s !== '0' && s.toLowerCase() !== 'unknown' ? s : null;
}

/** 'Right-Handed, Two-Handed Backhand' -> ['Right-Handed', 'Two-Handed Backhand'] */
export function splitStyle(style?: string | null): [string | null, string | null] {
  if (!style) return [null, null];
  const [plays, backhand] = style.split(',').map((part) => part.trim());
  return [plays || null, backhand || null];
}

export function moneyValue(money: string | null): number | null {
  if (!money) return null;
  const n = Number(money.replace(/[^0-9.]/g, ''));
  return Number.isFinite(n) && n > 0 ? n : null;
}
