const numberFormat = new Intl.NumberFormat('en-US');
const compactFormat = new Intl.NumberFormat('en-US', { notation: 'compact', maximumFractionDigits: 1 });

export function fmtNumber(n: number | null | undefined): string {
  return numberFormat.format(n ?? 0);
}

export function fmtCompact(n: number | null | undefined): string {
  const value = n ?? 0;
  return value < 10_000 ? numberFormat.format(value) : compactFormat.format(value);
}

export function plural(n: number, word: string): string {
  return `${fmtNumber(n)} ${word}${n === 1 ? '' : 's'}`;
}

export function fmtPercent(ratio: number | null | undefined, digits = 1): string {
  return `${((ratio ?? 0) * 100).toFixed(digits)}%`;
}

export function fmtDuration(totalSeconds: number | null | undefined): string {
  const s = Math.max(0, Math.round(totalSeconds ?? 0));
  if (s < 60) return `${s}s`;
  const minutes = Math.floor(s / 60);
  if (minutes < 60) return `${minutes}m ${String(s % 60).padStart(2, '0')}s`;
  const hours = Math.floor(minutes / 60);
  return `${hours}h ${String(minutes % 60).padStart(2, '0')}m`;
}

export function timeAgo(iso: string | null | undefined, now = Date.now()): string {
  if (!iso) return '—';
  const seconds = Math.max(0, Math.round((now - new Date(iso).getTime()) / 1000));
  if (seconds < 45) return seconds < 5 ? 'just now' : `${seconds}s ago`;
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `${minutes}m ago`;
  const hours = Math.round(minutes / 60);
  if (hours < 48) return `${hours}h ago`;
  return `${Math.round(hours / 24)}d ago`;
}

export function fmtDateTime(iso: string | null | undefined): string {
  if (!iso) return '—';
  return new Date(iso).toLocaleString('en-GB', {
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
}

export function fmtTime(iso: string | null | undefined): string {
  if (!iso) return '—';
  return new Date(iso).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
}

/** Chart bucket keys are local wall-clock times: 'YYYY-MM-DDTHH:00'. */
export function bucketLabel(bucket: string, kind: 'hour' | 'day'): string {
  const [datePart, timePart] = bucket.split('T');
  const [y, m, d] = datePart.split('-').map(Number);
  const date = new Date(y, m - 1, d);
  const day = date.toLocaleDateString('en-GB', { day: 'numeric', month: 'short' });
  return kind === 'hour' ? `${day}, ${timePart}` : day;
}

export function bucketTick(bucket: string, kind: 'hour' | 'day'): string {
  return kind === 'hour' ? bucket.split('T')[1] : bucketLabel(bucket, 'day');
}

/** Flag emoji for an ISO 3166 alpha-2 code ('DE' -> 🇩🇪). */
export function flag(countryCode: string | null | undefined): string {
  if (!countryCode || !/^[A-Za-z]{2}$/.test(countryCode)) return '🌐';
  return String.fromCodePoint(...countryCode.toUpperCase().split('').map((c) => 0x1f1a5 + c.charCodeAt(0)));
}

export function placeName(loc: { city?: string | null; region?: string | null; country?: string | null }): string {
  const parts = [loc.city, loc.region && loc.region !== loc.city ? loc.region : null, loc.country].filter(Boolean);
  return parts.length ? parts.join(', ') : 'Unknown location';
}

/** Relative change between two values, or null when there's no baseline to compare with. */
export function change(current: number, previous: number): number | null {
  if (!previous) return null;
  return (current - previous) / previous;
}
