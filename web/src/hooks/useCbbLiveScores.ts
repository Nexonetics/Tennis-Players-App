'use client';

import { useEffect, useRef, useState } from 'react';
import {
  CbbLiveScore,
  CbbScoreboardSlug,
  EspnCbbGame,
  espnDay,
  fetchCbbScoreboard,
  findScore,
} from '@/lib/cbbLiveScores';
import type { CbbGame } from '@/types';

const REFRESH_MS = 30_000;
/** Games tipping off within this window are watched, so they turn live without a reload. */
const LOOKAHEAD_MS = 10 * 60_000;
/** Games that tipped off longer ago than this are finished (and hidden by the page). */
const LOOKBACK_MS = 6 * 60 * 60_000;

interface DayEntry {
  games: EspnCbbGame[];
  fetchedAt: number;
}

/**
 * Live/final scores for the odds games, keyed by CbbGame.id. A day's scoreboard
 * is polled every 30s only while one of its tipped-off games is unfinished, so
 * nothing is fetched before tip-off or after the last final. Pauses while the
 * tab is hidden.
 */
export function useCbbLiveScores(games: CbbGame[], slug: CbbScoreboardSlug): Map<string, CbbLiveScore> {
  const [scores, setScores] = useState<Map<string, CbbLiveScore>>(() => new Map());
  const days = useRef(new Map<string, DayEntry>());
  const lastScore = useRef(new Map<string, string>());

  useEffect(() => {
    let cancelled = false;
    let inFlight: AbortController | null = null;
    let firstRun = true;

    const tick = async () => {
      if (inFlight || document.visibilityState !== 'visible') return;
      const now = Date.now();

      const watched = new Map<string, CbbGame[]>();
      for (const game of games) {
        const tipoff = Date.parse(game.commence_time);
        if (!game.home.team_id || !game.away.team_id) continue;
        if (tipoff > now + LOOKAHEAD_MS || tipoff < now - LOOKBACK_MS) continue;
        const day = espnDay(game.commence_time);
        watched.set(day, [...(watched.get(day) ?? []), game]);
      }

      const due = [...watched].filter(([day, dayGames]) => {
        const entry = days.current.get(`${slug}:${day}`);
        if (!entry) return true;
        if (now - entry.fetchedAt < REFRESH_MS - 1000) return false;
        return dayGames.some((g) => {
          const score = findScore(g, entry.games);
          return score === null || score.state === 'live';
        });
      });

      const controller = new AbortController();
      inFlight = controller;
      const results = await Promise.allSettled(due.map(([day]) => fetchCbbScoreboard(slug, day, controller.signal)));
      inFlight = null;
      if (cancelled) return;

      results.forEach((result, i) => {
        const key = `${slug}:${due[i][0]}`;
        if (result.status === 'fulfilled') {
          days.current.set(key, { games: result.value, fetchedAt: Date.now() });
        } else {
          // Keep the last scores and retry on the normal cadence.
          console.warn(result.reason);
          days.current.set(key, { games: days.current.get(key)?.games ?? [], fetchedAt: Date.now() });
        }
      });
      if (due.length === 0 && !firstRun) return;
      firstRun = false;

      const next = new Map<string, CbbLiveScore>();
      for (const game of games) {
        const entry = days.current.get(`${slug}:${espnDay(game.commence_time)}`);
        const score = entry ? findScore(game, entry.games) : null;
        if (!score) continue;
        const signature = `${score.away}-${score.home}`;
        const before = lastScore.current.get(game.id);
        lastScore.current.set(game.id, signature);
        next.set(game.id, { ...score, changed: score.state === 'live' && before !== undefined && before !== signature });
      }
      setScores(next);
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
  }, [games, slug]);

  return scores;
}
