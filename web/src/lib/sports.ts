export const SPORTS = ['Tennis', 'Table Tennis', 'Football', 'Basketball'] as const;

export type Sport = (typeof SPORTS)[number];

export type GenderCategory = 'Men' | 'Women';

/** Case-insensitive parse of a sport name (e.g. from a URL param). */
export function parseSport(value: string | null | undefined): Sport | null {
  if (!value) return null;
  const lower = value.toLowerCase();
  return SPORTS.find((s) => s.toLowerCase() === lower) ?? null;
}

/** Case-insensitive parse of a category/gender value (e.g. from URL params or raw records). */
export function parseCategory(value: string | null | undefined): GenderCategory | null {
  if (!value) return null;
  const lower = value.toLowerCase().trim();
  if (lower === 'women' || lower === 'wta' || lower === 'f' || lower === 'female') return 'Women';
  if (lower === 'men' || lower === 'atp' || lower === 'm' || lower === 'male') return 'Men';
  return null;
}

export function isTeamSport(sport: Sport): boolean {
  return sport === 'Football' || sport === 'Basketball';
}

export function getCategoryOptions(sport: Sport): { label: string; value: GenderCategory }[] {
  return sport === 'Tennis'
    ? [
        { label: 'ATP (Men)', value: 'Men' },
        { label: 'WTA (Women)', value: 'Women' },
      ]
    : [
        { label: 'Men', value: 'Men' },
        { label: 'Women', value: 'Women' },
      ];
}

export function getCategoryLabel(sport: Sport, gender?: string | null): string {
  const cat = parseCategory(gender) ?? 'Men';
  if (sport === 'Tennis') return cat === 'Women' ? 'WTA' : 'ATP';
  return cat === 'Women' ? "Women's" : "Men's";
}

export function getSportEmoji(sport: string): string {
  switch (sport) {
    case 'Tennis':
      return '🎾';
    case 'Table Tennis':
      return '🏓';
    case 'Football':
      return '⚽';
    case 'Basketball':
      return '🏀';
    default:
      return '🏆';
  }
}

/** Rankings use 9999 as the sentinel for "unranked". */
export function isRanked(ranking: number | undefined | null): ranking is number {
  return typeof ranking === 'number' && ranking > 0 && ranking < 9999;
}

export function formatRank(ranking: number | undefined | null, unranked = 'Unranked'): string {
  return isRanked(ranking) ? `#${ranking}` : unranked;
}
