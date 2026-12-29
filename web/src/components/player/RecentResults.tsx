'use client';

import React, { useEffect, useState } from 'react';
import Link from 'next/link';
import { getKalshiResults } from '@/lib/localDataService';
import { formatFullDate } from '@/lib/format';
import type { KalshiMatchResult } from '@/types';

/** A tennis player's latest ITF singles matches; renders nothing when there are none. */
export function RecentResults({ playerId }: { playerId: string }) {
  const [loaded, setLoaded] = useState<{ playerId: string; results: KalshiMatchResult[] } | null>(null);

  useEffect(() => {
    let cancelled = false;
    getKalshiResults(playerId).then((results) => !cancelled && setLoaded({ playerId, results }));
    return () => {
      cancelled = true;
    };
  }, [playerId]);

  const results = loaded?.playerId === playerId ? loaded.results : [];
  if (results.length === 0) return null;
  return (
    <div className="bg-white rounded-3xl p-4 sm:p-6 border border-slate-100 shadow-sm">
      <h3 className="text-base sm:text-lg font-bold text-slate-800">Recent Results</h3>
      <p className="text-[11px] sm:text-xs text-slate-500">ITF singles matches listed on Kalshi, last 90 days</p>
      <ul className="mt-3 divide-y divide-slate-100">
        {results.map(([date, result, opponent, opponentId, tournament], i) => (
          <li key={i} className="flex items-center gap-3 py-2.5 text-xs sm:text-sm">
            <span
              className={`w-7 h-7 shrink-0 rounded-full flex items-center justify-center text-xs font-extrabold ${
                result === 'W' ? 'bg-emerald-100 text-emerald-800' : 'bg-slate-100 text-slate-600'
              }`}
            >
              <span aria-hidden="true">{result}</span>
              <span className="sr-only">{result === 'W' ? 'Won' : 'Lost'}</span>
            </span>
            <div className="min-w-0 flex-1">
              <div className="font-bold text-slate-800 break-words">
                vs{' '}
                {opponentId ? (
                  <Link href={`/player?id=${encodeURIComponent(opponentId)}&sport=Tennis`} className="hover:text-brand-pink hover:underline">
                    {opponent}
                  </Link>
                ) : (
                  opponent
                )}
              </div>
              <div className="text-[11px] sm:text-xs text-slate-500">{tournament}</div>
            </div>
            <span className="shrink-0 text-[11px] sm:text-xs text-slate-500">{formatFullDate(date)}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}
