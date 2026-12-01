'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { SCORE_SOURCES, ScoreGame, fetchLeagueScores, scoreSignature, sortGames } from '@/lib/liveScores';

/** Leagues with a game in progress (or about to start) refresh this often. */
const LIVE_REFRESH_MS = 30_000;
/** Every league refreshes at least this often. */
const FULL_REFRESH_MS = 5 * 60_000;
/** A fixture starting within this window counts as "about to start". */
const STARTING_SOON_MS = 15 * 60_000;

export type LiveScoresStatus = 'loading' | 'ready' | 'error';

interface LeagueEntry {
  games: ScoreGame[];
  fetchedAt: number;
}

function isHot(entry: LeagueEntry, now: number): boolean {
  return entry.games.some(
    (g) => g.state === 'live' || (g.state === 'upcoming' && Date.parse(g.startsAt) - now <= STARTING_SOON_MS),
  );
}

/**
 * Polls ESPN scoreboards. Only leagues with live action are polled every 30s, so
 * a quiet league costs one request every 5 minutes. Polling pauses while the tab
 * is hidden and catches up when it becomes visible again.
 */
export function useLiveScores() {
  const [games, setGames] = useState<ScoreGame[]>([]);
  const [status, setStatus] = useState<LiveScoresStatus>('loading');
  const [updatedAt, setUpdatedAt] = useState<Date | null>(null);
  const [isRefreshing, setIsRefreshing] = useState(false);

  const leagues = useRef(new Map<string, LeagueEntry>());
  const signatures = useRef(new Map<string, string>());
  const inFlight = useRef<AbortController | null>(null);
  const hasData = useRef(false);

  const load = useCallback(async (force: boolean) => {
    if (inFlight.current) return;
    const now = Date.now();
    const due = SCORE_SOURCES.filter((source) => {
      const entry = leagues.current.get(source.path);
      if (force || !entry) return true;
      const age = now - entry.fetchedAt;
      // The 1s slack keeps a league on the 30s cadence despite timer jitter.
      return age >= FULL_REFRESH_MS || (isHot(entry, now) && age >= LIVE_REFRESH_MS - 1000);
    });
    if (due.length === 0) return;

    const controller = new AbortController();
    inFlight.current = controller;
    const results = await Promise.allSettled(due.map((source) => fetchLeagueScores(source, controller.signal)));
    if (inFlight.current === controller) inFlight.current = null;
    if (controller.signal.aborted) return;

    const fetchedAt = Date.now();
    let succeeded = 0;
    results.forEach((result, i) => {
      const path = due[i].path;
      if (result.status === 'fulfilled') {
        succeeded++;
        leagues.current.set(path, { games: result.value, fetchedAt });
      } else {
        // Keep what we had, and back off to the normal cadence instead of retrying every tick.
        console.warn(result.reason);
        leagues.current.set(path, { games: leagues.current.get(path)?.games ?? [], fetchedAt });
      }
    });

    if (succeeded > 0) hasData.current = true;
    if (!hasData.current) {
      setStatus('error');
      return;
    }

    // Flag live games whose score moved since the last refresh so the panel can flash them.
    const merged = sortGames([...leagues.current.values()].flatMap((entry) => entry.games)).map((game) => {
      const signature = scoreSignature(game);
      const before = signatures.current.get(game.id);
      signatures.current.set(game.id, signature);
      return { ...game, scoreChanged: game.state === 'live' && before !== undefined && before !== signature };
    });

    setGames(merged);
    setStatus('ready');
    if (succeeded > 0) setUpdatedAt(new Date(fetchedAt));
  }, []);

  useEffect(() => {
    const tick = () => {
      if (document.visibilityState === 'visible') void load(false);
    };
    void load(true);
    const timer = window.setInterval(tick, LIVE_REFRESH_MS);
    document.addEventListener('visibilitychange', tick);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', tick);
      inFlight.current?.abort();
      inFlight.current = null;
    };
  }, [load]);

  const refresh = useCallback(async () => {
    setIsRefreshing(true);
    setStatus((s) => (s === 'error' ? 'loading' : s));
    try {
      await load(true);
    } finally {
      setIsRefreshing(false);
    }
  }, [load]);

  return { games, status, updatedAt, isRefreshing, refresh };
}
