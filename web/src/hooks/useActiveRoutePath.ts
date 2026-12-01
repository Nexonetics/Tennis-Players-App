'use client';

import { useSelectedLayoutSegment } from 'next/navigation';
import { getPathFromLayoutSegment } from '@/lib/nav';

/**
 * Returns the normalized route path of the segment actually rendered inside
 * the root layout rather than `usePathname()`, preventing nav indicators from
 * highlighting another tab when a static host falls back to `/index.html`.
 */
export function useActiveRoutePath(): string {
  return getPathFromLayoutSegment(useSelectedLayoutSegment());
}
