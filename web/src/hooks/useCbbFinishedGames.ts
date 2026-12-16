'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { CbbScoreboardSlug, EspnCbbGame, fetchCbbScoreboard } from '@/lib/cbbLiveScores';

/** How often a day with games still being played is refetched, so newly finished games show up. */
const REFRESH_MS = 60_000;
/** A 'pre' game this long past its tip-off is never going to start (stale listing); stop waiting on it. */
const STALE_PRE_MS = 6 * 60 * 60_000;

interface DayEntry {
  status: 'ok' | 'error';
  games: EspnCbbGame[];
  fetchedAt: number;
}

export interface CbbScoreboardDay {
  /** ESPN Eastern day, "20261206". */
  day: string;
  status: 'loading' | 'ok' | 'error';
  games: EspnCbbGame[];
  /** When the day was last fetched (ms), or null before the first fetch. */
  fetchedAt: number | null;
}

/** Still worth refetching: a game is in progress, or one should have tipped off by now. */
function hasUnfinishedGames(games: EspnCbbGame[], now: number): boolean {
  return games.some((g) => {
    if (g.state === 'live') return true;
    if (g.state !== 'pre') return false;
    const tipoff = Date.parse(g.startsAt);
    return tipoff <= now && now - tipoff < STALE_PRE_MS;
  });
}

/**
 * ESPN's full Division I scoreboard for each of `days`. Past days are fetched
 * once; a day is refetched every minute only while it still has games being
 * played. Pauses while the tab is hidden; failed days retry on the same cadence.
 * Changing `refreshKey` refetches every day at once (a manual refresh).
 */
export function useCbbFinishedGames(slug: CbbScoreboardSlug, days: string[], refreshKey = 0): CbbScoreboardDay[] {
  const [entries, setEntries] = useState<Map<string, DayEntry>>(() => new Map());
  const cache = useRef(new Map<string, DayEntry>());
  const lastRefreshKey = useRef(refreshKey);
  const daysKey = days.join(',');

  useEffect(() => {
    const dayList = daysKey ? daysKey.split(',') : [];
    let cancelled = false;
    let inFlight: AbortController | null = null;
    let force = refreshKey !== lastRefreshKey.current;
    lastRefreshKey.current = refreshKey;

    const tick = async () => {
      if (inFlight || document.visibilityState !== 'visible') return;
      const now = Date.now();

      const due = force ? dayList : dayList.filter((day) => {
        const entry = cache.current.get(`${slug}:${day}`);
        if (!entry) return true;
        if (now - entry.fetchedAt < REFRESH_MS - 1000) return false;
        return entry.status === 'error' || hasUnfinishedGames(entry.games, now);
      });
      force = false;
      if (due.length === 0) return;

      const controller = new AbortController();
      inFlight = controller;
      const results = await Promise.allSettled(due.map((day) => fetchCbbScoreboard(slug, day, controller.signal)));
      inFlight = null;
      if (cancelled) return;

      results.forEach((result, i) => {
        const key = `${slug}:${due[i]}`;
        const previous = cache.current.get(key);
        if (result.status === 'fulfilled') {
          cache.current.set(key, { status: 'ok', games: result.value, fetchedAt: Date.now() });
        } else {
          console.warn(result.reason);
          // Keep results that already loaded; only show an error when there is nothing to show.
          cache.current.set(
            key,
            previous?.status === 'ok'
              ? { ...previous, fetchedAt: Date.now() }
              : { status: 'error', games: [], fetchedAt: Date.now() },
          );
        }
      });
      setEntries(new Map(cache.current));
    };

    const onVisible = () => void tick();
    void tick();
    const timer = window.setInterval(onVisible, REFRESH_MS);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      cancelled = true;
      inFlight?.abort();
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [slug, daysKey, refreshKey]);

  return useMemo(
    () =>
      (daysKey ? daysKey.split(',') : []).map((day) => {
        const entry = entries.get(`${slug}:${day}`);
        return { day, status: entry?.status ?? 'loading', games: entry?.games ?? [], fetchedAt: entry?.fetchedAt ?? null };
      }),
    [entries, slug, daysKey],
  );
}
