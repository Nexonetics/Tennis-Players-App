'use client';

import React, { useMemo, useState } from 'react';
import Image from 'next/image';
import { CalendarClock, ChevronDown, Radio, RotateCw, Trophy } from 'lucide-react';
import { useLiveScores } from '@/hooks/useLiveScores';
import { SCORE_SPORTS, ScoreGame, ScoreSide, ScoreSport, scoreSignature } from '@/lib/liveScores';
import { getSportEmoji } from '@/lib/sports';

type Filter = 'All' | ScoreSport;
const FILTERS: Filter[] = ['All', ...SCORE_SPORTS];

const SECTION_LIMITS = { live: 6, final: 6, upcoming: 4 } as const;

const timeFormat = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' });
const weekdayFormat = new Intl.DateTimeFormat(undefined, { weekday: 'short' });

/** Whole local days from today: 0 today, -1 yesterday, 1 tomorrow. */
function dayOffset(iso: string): number {
  const date = new Date(iso);
  const today = new Date();
  const startOf = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  return Math.round((startOf(date) - startOf(today)) / 86_400_000);
}

function dayLabel(iso: string): string {
  const offset = dayOffset(iso);
  if (offset === 0) return 'Today';
  if (offset === -1) return 'Yesterday';
  if (offset === 1) return 'Tomorrow';
  return weekdayFormat.format(new Date(iso));
}

function kickoffLabel(game: ScoreGame): string {
  if (!game.timeKnown) return dayLabel(game.startsAt);
  const time = timeFormat.format(new Date(game.startsAt));
  return dayOffset(game.startsAt) === 0 ? time : `${dayLabel(game.startsAt)} ${time}`;
}

function resultLabel(game: ScoreGame): string {
  const status = game.status || 'Final';
  return dayOffset(game.startsAt) === 0 ? status : `${status} · ${dayLabel(game.startsAt)}`;
}

// --- Rows ---

function SideBadge({ src, name }: { src?: string; name: string }) {
  const [failedSrc, setFailedSrc] = useState<string | null>(null);
  if (!src || failedSrc === src) {
    return (
      <span
        aria-hidden="true"
        className="w-5 h-5 rounded-full bg-slate-100 text-slate-500 text-[9px] font-bold flex items-center justify-center shrink-0"
      >
        {name.charAt(0)}
      </span>
    );
  }
  return (
    <Image src={src} alt="" width={20} height={20} className="w-5 h-5 object-contain shrink-0" onError={() => setFailedSrc(src)} />
  );
}

function SideRow({ side, game }: { side: ScoreSide; game: ScoreGame }) {
  const decided = game.state === 'final' && game.sides.some((s) => s.winner);
  const nameClass = decided
    ? side.winner
      ? 'font-bold text-slate-900'
      : 'font-medium text-slate-500'
    : 'font-semibold text-slate-800';
  const scoreClass = decided && !side.winner ? 'text-slate-400' : 'text-slate-900';

  return (
    <div className="flex items-center justify-between gap-2">
      <div className="flex items-center gap-2 min-w-0">
        <SideBadge src={side.logo} name={side.name} />
        <span title={side.fullName} className={`text-xs truncate ${nameClass}`}>
          {side.name}
        </span>
      </div>

      {side.sets ? (
        <span className={`flex items-center gap-1.5 text-xs font-bold tabular-nums shrink-0 ${scoreClass}`}>
          {side.sets.map((games, i) => (
            <span
              key={i}
              className={`w-3 text-center ${game.state === 'live' && i === side.sets!.length - 1 ? 'text-[#FA2E72]' : ''}`}
            >
              {games}
            </span>
          ))}
        </span>
      ) : (
        side.score !== undefined && (
          <span className={`text-sm font-bold tabular-nums shrink-0 ${scoreClass}`}>{side.score}</span>
        )
      )}
    </div>
  );
}

function GameMeta({ game, children }: { game: ScoreGame; children: React.ReactNode }) {
  const context = [game.event, game.round].filter(Boolean).join(' · ');
  return (
    <div className="flex items-center justify-between gap-2 mb-2">
      <div className="flex items-center gap-1.5 min-w-0 text-[10px]">
        <span className="px-2 py-0.5 rounded-md bg-[#FDF2F4] text-[#FA2E72] font-semibold tracking-wide whitespace-nowrap shrink-0">
          <span aria-hidden="true">{getSportEmoji(game.sport)} </span>
          {game.league}
        </span>
        {context && (
          <span title={context} className="text-slate-400 font-medium truncate">
            {context}
          </span>
        )}
      </div>
      {children}
    </div>
  );
}

function LiveGame({ game }: { game: ScoreGame }) {
  const detail = game.status && !/^in progress$/i.test(game.status) ? game.status : null;
  return (
    <li
      className={`rounded-2xl border border-pink-100 bg-gradient-to-br from-[#FDF2F4] via-white to-white p-3 ${
        game.scoreChanged ? 'animate-score-flash' : ''
      }`}
    >
      <GameMeta game={game}>
        <span className="flex items-center gap-1.5 shrink-0">
          {detail && <span className="text-[10px] font-semibold text-[#FA2E72] whitespace-nowrap">{detail}</span>}
          <span className="flex items-center gap-1 px-1.5 py-0.5 rounded-full bg-[#FA2E72] text-white text-[9px] font-bold tracking-wider uppercase">
            <span className="relative flex h-1.5 w-1.5">
              <span className="animate-ping absolute inline-flex h-full w-full rounded-full bg-white opacity-75" />
              <span className="relative inline-flex rounded-full h-1.5 w-1.5 bg-white" />
            </span>
            Live
          </span>
        </span>
      </GameMeta>
      <div className="flex flex-col gap-1.5">
        <SideRow side={game.sides[0]} game={game} />
        <SideRow side={game.sides[1]} game={game} />
      </div>
    </li>
  );
}

function ListedGame({ game }: { game: ScoreGame }) {
  const label = game.state === 'final' ? resultLabel(game) : kickoffLabel(game);
  return (
    <li className="py-2.5 first:pt-0 last:pb-0">
      <GameMeta game={game}>
        <span className="text-[10px] font-semibold text-slate-400 whitespace-nowrap shrink-0">{label}</span>
      </GameMeta>
      <div className="flex flex-col gap-1.5">
        <SideRow side={game.sides[0]} game={game} />
        <SideRow side={game.sides[1]} game={game} />
      </div>
    </li>
  );
}

// --- Sections ---

function ScoreSection({
  title,
  icon: Icon,
  games,
  limit,
  emptyText,
  variant,
}: {
  title: string;
  icon: React.ElementType;
  games: ScoreGame[];
  limit: number;
  emptyText?: string;
  variant: 'live' | 'list';
}) {
  const [expanded, setExpanded] = useState(false);
  if (games.length === 0 && !emptyText) return null;
  const visible = expanded ? games : games.slice(0, limit);
  const hidden = games.length - limit;

  return (
    <section aria-label={title}>
      <h3 className="flex items-center gap-1.5 mb-2 text-[10px] font-bold uppercase tracking-wider text-slate-400">
        <Icon className="w-3 h-3" />
        {title}
        {games.length > 0 && <span className="text-slate-300">· {games.length}</span>}
      </h3>

      {games.length === 0 ? (
        <p className="text-xs text-slate-400 font-medium py-1">{emptyText}</p>
      ) : variant === 'live' ? (
        <ul className="flex flex-col gap-2">
          {visible.map((game) => (
            // Keyed by score so the card remounts, and the flash replays, on every score change.
            <LiveGame key={`${game.id}:${scoreSignature(game)}`} game={game} />
          ))}
        </ul>
      ) : (
        <ul className="divide-y divide-slate-100">
          {visible.map((game) => (
            <ListedGame key={game.id} game={game} />
          ))}
        </ul>
      )}

      {hidden > 0 && (
        <button
          type="button"
          onClick={() => setExpanded((e) => !e)}
          aria-expanded={expanded}
          className="mt-2 flex items-center gap-1 text-[11px] font-semibold text-[#FA2E72] hover:text-[#E02263] cursor-pointer"
        >
          {expanded ? 'Show less' : `Show ${hidden} more`}
          <ChevronDown className={`w-3 h-3 transition-transform ${expanded ? 'rotate-180' : ''}`} />
        </button>
      )}
    </section>
  );
}

function LoadingRows() {
  return (
    <div className="flex flex-col gap-3" aria-hidden="true">
      {[0, 1, 2].map((i) => (
        <div key={i} className="rounded-2xl border border-slate-100 p-3 animate-pulse">
          <div className="h-3 w-20 rounded bg-slate-100 mb-3" />
          <div className="h-3 w-full rounded bg-slate-100 mb-2" />
          <div className="h-3 w-4/5 rounded bg-slate-100" />
        </div>
      ))}
    </div>
  );
}

// --- Panel ---

export function LiveScoresPanel({ className = '' }: { className?: string }) {
  const { games, status, updatedAt, isRefreshing, refresh } = useLiveScores();
  const [filter, setFilter] = useState<Filter>('All');

  const liveBySport = useMemo(() => {
    const counts = new Map<Filter, number>();
    for (const g of games) {
      if (g.state !== 'live') continue;
      counts.set(g.sport, (counts.get(g.sport) ?? 0) + 1);
      counts.set('All', (counts.get('All') ?? 0) + 1);
    }
    return counts;
  }, [games]);

  const { live, results, upcoming } = useMemo(() => {
    const shown = filter === 'All' ? games : games.filter((g) => g.sport === filter);
    return {
      live: shown.filter((g) => g.state === 'live'),
      results: shown.filter((g) => g.state === 'final'),
      upcoming: shown.filter((g) => g.state === 'upcoming'),
    };
  }, [games, filter]);

  const liveCount = liveBySport.get('All') ?? 0;
  const filterLabel = filter === 'All' ? '' : `${filter} `;

  return (
    <section
      aria-labelledby="live-scores-heading"
      className={`w-full bg-white rounded-3xl border border-slate-100 shadow-xs flex flex-col overflow-hidden ${className}`.trim()}
    >
      {/* Header */}
      <div className="flex items-center justify-between gap-3 px-4 sm:px-5 pt-4 sm:pt-5 pb-3">
        <div className="flex items-center gap-2 min-w-0">
          <Radio className={`w-4 h-4 text-[#FA2E72] shrink-0 ${liveCount > 0 ? 'animate-pulse' : ''}`} />
          <h2 id="live-scores-heading" className="text-sm font-bold text-slate-900 tracking-tight">
            Live Scores
          </h2>
          {liveCount > 0 && (
            <span className="px-2 py-0.5 rounded-full bg-[#FDF2F4] text-[#FA2E72] text-[10px] font-bold whitespace-nowrap">
              {liveCount} live
            </span>
          )}
        </div>
        <button
          type="button"
          onClick={() => void refresh()}
          disabled={isRefreshing || status === 'loading'}
          aria-label="Refresh scores"
          title="Refresh scores"
          className="w-8 h-8 rounded-full flex items-center justify-center text-slate-400 hover:text-[#FA2E72] hover:bg-[#FDF2F4] transition-colors cursor-pointer disabled:cursor-default disabled:hover:bg-transparent disabled:hover:text-slate-400 shrink-0"
        >
          <RotateCw className={`w-4 h-4 ${isRefreshing ? 'animate-spin' : ''}`} />
        </button>
      </div>

      {/* Sport filter */}
      <div className="px-4 sm:px-5 pb-3 shrink-0">
        <div role="group" aria-label="Filter scores by sport" className="flex bg-slate-50 border border-slate-100 rounded-full p-1">
          {FILTERS.map((f) => {
            const active = filter === f;
            const live = f === 'All' ? 0 : (liveBySport.get(f) ?? 0);
            return (
              <button
                key={f}
                type="button"
                aria-pressed={active}
                onClick={() => setFilter(f)}
                className={`flex-1 flex items-center justify-center gap-1 px-1.5 py-1.5 rounded-full text-[11px] font-bold whitespace-nowrap transition-colors cursor-pointer ${
                  active ? 'bg-[#FA2E72] text-white shadow-sm' : 'text-slate-600 hover:bg-white'
                }`}
              >
                {f}
                {live > 0 && (
                  <>
                    <span aria-hidden="true" className={`w-1.5 h-1.5 rounded-full ${active ? 'bg-white' : 'bg-[#FA2E72]'}`} />
                    <span className="sr-only">({live} live)</span>
                  </>
                )}
              </button>
            );
          })}
        </div>
      </div>

      {/* Body: scrolls inside the panel when it sits beside the page content */}
      <div className="flex-1 min-h-0 xl:overflow-y-auto border-t border-slate-100 px-4 sm:px-5 py-4">
        {status === 'loading' ? (
          <LoadingRows />
        ) : status === 'error' ? (
          <div className="flex flex-col items-center text-center gap-2 py-6">
            <p className="text-sm font-semibold text-slate-700">Couldn&apos;t load scores</p>
            <p className="text-xs text-slate-400">Check your connection and try again.</p>
            <button
              type="button"
              onClick={() => void refresh()}
              className="mt-1 px-4 py-2 rounded-full bg-[#FA2E72] hover:bg-[#E02263] text-white text-xs font-semibold cursor-pointer"
            >
              Retry
            </button>
          </div>
        ) : live.length + results.length + upcoming.length === 0 ? (
          <p className="text-xs text-slate-400 font-medium text-center py-6">
            No {filterLabel}games today or in the last few days.
          </p>
        ) : (
          // Keyed by filter so "show more" collapses again when the sport changes.
          <div key={filter} className="flex flex-col gap-5">
            <ScoreSection
              title="Live now"
              icon={Radio}
              games={live}
              limit={SECTION_LIMITS.live}
              emptyText={`No ${filterLabel}games in progress right now.`}
              variant="live"
            />
            <ScoreSection title="Latest results" icon={Trophy} games={results} limit={SECTION_LIMITS.final} variant="list" />
            <ScoreSection title="Coming up" icon={CalendarClock} games={upcoming} limit={SECTION_LIMITS.upcoming} variant="list" />
          </div>
        )}
      </div>

      {/* Footer */}
      <div className="px-4 sm:px-5 py-2.5 border-t border-slate-100 text-[10px] text-slate-400 font-medium flex items-center justify-between gap-2 shrink-0">
        <span>{updatedAt ? `Updated ${timeFormat.format(updatedAt)}` : 'Updating…'}</span>
        <span>Scores via ESPN</span>
      </div>
    </section>
  );
}
