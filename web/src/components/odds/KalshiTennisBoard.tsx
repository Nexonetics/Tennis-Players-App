'use client';

import React, { useEffect, useId, useMemo, useState } from 'react';
import Link from 'next/link';
import { ArrowLeftRight, Check, ChevronDown, Clock, Loader2 } from 'lucide-react';
import { DoublesComparison, MatchComparison } from '@/components/odds/MatchComparison';
import { buildPlayerLookup, hasProfile, kalshiEventUrl, marketGender, playerHref, unknownPlayer, type PlayerLookup } from '@/lib/kalshiPlayers';
import { getKalshiTennis, getKalshiTennisAthletes } from '@/lib/localDataService';
import type { GenderCategory } from '@/lib/sports';
import type { KalshiTennisBoard as Board, KalshiTennisMatch } from '@/types';

const POLL_MS = 60_000;
/** While a match is being played, to keep its score current. */
const LIVE_POLL_MS = 20_000;
/** The backend refreshes finished matches every five minutes. */
const FINISHED_POLL_MS = 300_000;
/** The last board seen, shown at once on the next visit while new prices load. Older than this, it isn't shown. */
const SAVED_KEY = 'kalshi_tennis_board';
const SAVED_MAX_AGE_MS = 60 * 60_000;

function readSavedBoard(): Board | null {
  try {
    const board = JSON.parse(window.localStorage.getItem(SAVED_KEY) ?? 'null') as Board | null;
    return board && Date.now() - Date.parse(board.fetched_at) < SAVED_MAX_AGE_MS ? board : null;
  } catch {
    return null;
  }
}

function saveBoard(board: Board) {
  try {
    window.localStorage.setItem(SAVED_KEY, JSON.stringify(board));
  } catch {
    // Storage full or blocked: the next visit just waits for the prices.
  }
}

type View = 'matches' | 'futures';
type MatchState = KalshiTennisMatch['state'];

const STATE_TABS: [MatchState, string][] = [
  ['upcoming', 'Upcoming'],
  ['live', 'Live'],
  ['final', 'Finished'],
];
const FUTURES_SHOWN = 8;

const pct = (p: number | null | undefined) => (p == null ? '–' : p < 0.01 ? '<1%' : `${Math.round(p * 100)}%`);
const formatTime = (iso: string) =>
  new Date(iso).toLocaleString(undefined, {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
    timeZoneName: 'short',
  });

function chipClass(active: boolean) {
  return `shrink-0 px-3.5 py-2 rounded-full text-xs font-bold border transition-colors cursor-pointer ${
    active ? 'bg-slate-900 text-white border-transparent' : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-50'
  }`;
}

/** Every Kalshi tennis match (ATP, WTA, Challengers, ITF, doubles) and the tournament-winner markets. */
export function KalshiTennisBoard() {
  // undefined while loading, null when Kalshi can't be reached.
  const [board, setBoard] = useState<Board | null | undefined>(undefined);
  const [finished, setFinished] = useState<Board | null | undefined>(undefined);
  /** The board on screen is the saved one from an earlier visit. */
  const [stale, setStale] = useState(false);
  const [view, setView] = useState<View>('matches');
  /** The tab picked; until then, Live when there is any live match. */
  const [pickedState, setState] = useState<MatchState | null>(null);
  const [tour, setTour] = useState('all');
  const [futuresTour, setFuturesTour] = useState<'all' | 'atp' | 'wta'>('all');
  // Until the player profiles load, names simply aren't links.
  const [lookup, setLookup] = useState<PlayerLookup | null>(null);

  useEffect(() => {
    let cancelled = false;
    getKalshiTennisAthletes()
      .then((athletes) => !cancelled && setLookup(() => buildPlayerLookup(athletes)))
      .catch((err) => console.error('Failed to load tennis player profiles', err));
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    let cancelled = false;
    let finishedAt = 0;
    let loadedAt = 0;
    let anyLive = false;
    const load = async () => {
      if (document.visibilityState !== 'visible') return;
      if (Date.now() - loadedAt < (anyLive ? LIVE_POLL_MS : POLL_MS) - 1_000) return;
      loadedAt = Date.now();
      const open = await getKalshiTennis('open');
      if (cancelled) return;
      if (open) {
        live = true;
        anyLive = open.tours.some((t) => t.matches.some((m) => m.state === 'live'));
        setStale(false);
        saveBoard(open);
      }
      setBoard((prev) => open ?? prev ?? null);
      // After the open matches, not alongside: Kalshi rate-limits bursts, which would slow both down.
      if (Date.now() - finishedAt < FINISHED_POLL_MS) return;
      const done = await getKalshiTennis('finished');
      if (cancelled) return;
      if (done) finishedAt = Date.now();
      setFinished((prev) => done ?? prev ?? null);
    };
    // Show the last known board (this browser's, else the backend's) until live prices arrive.
    let live = false;
    const showSaved = async () => {
      const saved = readSavedBoard() ?? (await getKalshiTennis('saved'));
      if (!saved || live || cancelled) return;
      setBoard(saved);
      setStale(true);
    };
    showSaved();
    load();
    const timer = window.setInterval(load, LIVE_POLL_MS);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, []);

  const tours = useMemo(() => {
    const done = new Map((finished?.tours ?? []).map((t) => [t.key, t.matches.filter((m) => m.state === 'final')]));
    return (board?.tours ?? []).map((t) => {
      const final = done.get(t.key) ?? [];
      const finalEvents = new Set(final.map((m) => m.event));
      return { ...t, matches: [...t.matches.filter((m) => !finalEvents.has(m.event)), ...final] };
    });
  }, [board, finished]);
  const counts = useMemo(() => {
    const c: Record<MatchState, number> = { upcoming: 0, live: 0, final: 0 };
    for (const t of tours) for (const m of t.matches) c[m.state] += 1;
    return c;
  }, [tours]);
  const state = pickedState ?? (counts.live > 0 ? 'live' : 'upcoming');
  const toursInState = tours
    .map((t) => ({ ...t, matches: t.matches.filter((m) => m.state === state) }))
    .filter((t) => t.matches.length > 0);
  const shownTour = toursInState.some((t) => t.key === tour) ? tour : 'all';
  const matches = toursInState
    .filter((t) => shownTour === 'all' || t.key === shownTour)
    .flatMap((t) => t.matches.map((m) => ({ ...m, tourLabel: t.label })))
    .sort((a, b) => (state === 'final' ? b.start.localeCompare(a.start) : a.start.localeCompare(b.start)));

  // Group by tournament, keeping the order of each group's first match.
  const groups: { name: string; matches: typeof matches }[] = [];
  for (const m of matches) {
    const name = `${m.tourLabel} · ${m.tournament || 'Tennis'}`;
    const group = groups.find((g) => g.name === name);
    if (group) group.matches.push(m);
    else groups.push({ name, matches: [m] });
  }

  const futures = (board?.futures ?? []).filter((f) => futuresTour === 'all' || f.tour === futuresTour);

  return (
    <div className="flex flex-col gap-5 sm:gap-6 w-full max-w-6xl mx-auto pb-12">
      <h1 className="sr-only">Kalshi Tennis</h1>

      <div className="flex flex-col md:flex-row md:items-center justify-between gap-2.5">
        <div className="flex bg-white rounded-full p-1 border border-slate-200 shadow-xs">
          {(
            [
              ['matches', 'Matches'],
              ['futures', 'Tournament winners'],
            ] as const
          ).map(([value, label]) => (
            <button
              key={value}
              type="button"
              aria-pressed={view === value}
              onClick={() => setView(value)}
              className={`flex-1 md:flex-none px-2.5 sm:px-6 py-2 rounded-full text-xs font-bold whitespace-nowrap transition-all cursor-pointer ${
                view === value ? 'bg-slate-900 text-white shadow-sm' : 'text-slate-600 hover:bg-slate-50'
              }`}
            >
              {label}
            </button>
          ))}
        </div>
        <p className="flex items-center gap-1.5 text-xs font-medium text-slate-500">
          <span className={`w-1.5 h-1.5 shrink-0 rounded-full animate-pulse ${stale ? 'bg-amber-500' : 'bg-emerald-500'}`} aria-hidden="true" />
          {stale && board
            ? `Prices from ${formatTime(board.fetched_at)} · updating…`
            : `Live prices ${counts.live > 0 ? 'and scores ' : ''}from Kalshi, every ATP, WTA, Challenger and ITF match it lists · refreshes every ${counts.live > 0 ? '20 seconds' : 'minute'}`}
        </p>
      </div>

      {board === undefined ? (
        <p className="flex items-center justify-center gap-2 py-16 text-sm font-medium text-slate-500">
          <Loader2 className="w-5 h-5 animate-spin text-brand-pink" aria-hidden="true" />
          Loading Kalshi tennis…
        </p>
      ) : board === null ? (
        <div className="bg-white rounded-3xl p-8 text-center border border-slate-200 text-sm text-slate-600">
          Couldn&apos;t reach Kalshi. Retrying every minute.
        </div>
      ) : view === 'matches' ? (
        <div className="flex flex-col gap-4">
          <div
            className="flex gap-4 sm:gap-6 overflow-x-auto scrollbar-hide shadow-[inset_0_-1px_0_var(--color-slate-200)]"
            role="group"
            aria-label="Match status"
          >
            {STATE_TABS.map(([value, label]) => (
              <button
                key={value}
                type="button"
                aria-pressed={state === value}
                onClick={() => setState(value)}
                className={`shrink-0 border-b-2 px-1 pt-1 pb-2.5 text-sm font-bold whitespace-nowrap transition-colors cursor-pointer ${
                  state === value ? 'border-brand-pink text-slate-900' : 'border-transparent text-slate-500 hover:text-slate-700'
                }`}
              >
                {label} <span className="opacity-60 tabular-nums">{value === 'final' && finished === undefined ? '…' : counts[value]}</span>
              </button>
            ))}
          </div>

          {toursInState.length > 1 && (
            <div className="flex gap-2 overflow-x-auto scrollbar-hide -mx-4 px-4 sm:mx-0 sm:px-0" role="group" aria-label="Tour">
              <button type="button" aria-pressed={shownTour === 'all'} onClick={() => setTour('all')} className={chipClass(shownTour === 'all')}>
                All tours <span className="opacity-60 tabular-nums">{toursInState.reduce((n, t) => n + t.matches.length, 0)}</span>
              </button>
              {toursInState.map((t) => (
                <button key={t.key} type="button" aria-pressed={shownTour === t.key} onClick={() => setTour(t.key)} className={chipClass(shownTour === t.key)}>
                  {t.label} <span className="opacity-60 tabular-nums">{t.matches.length}</span>
                </button>
              ))}
            </div>
          )}

          {groups.length === 0 && state === 'final' && finished === undefined ? (
            <p className="flex items-center justify-center gap-2 py-16 text-sm font-medium text-slate-500">
              <Loader2 className="w-5 h-5 animate-spin text-brand-pink" aria-hidden="true" />
              Loading finished matches…
            </p>
          ) : groups.length === 0 ? (
            <div className="bg-white rounded-3xl p-8 sm:p-10 text-center border border-slate-200 shadow-xs">
              <p className="text-slate-700 font-semibold">
                No {state === 'final' ? 'finished' : state} tennis matches on Kalshi right now.
              </p>
              <p className="text-slate-500 text-sm mt-1">
                {state === 'live'
                  ? 'Matches move here once they start.'
                  : state === 'final'
                    ? 'Results from the last three days show here.'
                    : 'ATP and WTA match markets open as the new season starts in early January; the Australian Open begins 17 January.'}
              </p>
            </div>
          ) : (
            groups.map((g) => (
              <section key={g.name} className="flex flex-col gap-2.5" aria-label={g.name}>
                <h2 className="text-[11px] uppercase tracking-wider font-extrabold text-slate-500">
                  {g.name} <span className="font-semibold text-slate-400">· {g.matches.length}</span>
                </h2>
                <div className="grid grid-cols-1 items-start gap-2.5 md:grid-cols-2">
                  {g.matches.map((m) => (
                    <MatchCard key={m.event} match={m} lookup={lookup} />
                  ))}
                </div>
              </section>
            ))
          )}
        </div>
      ) : (
        <div className="flex flex-col gap-4">
          <div className="flex gap-2" role="group" aria-label="Tour">
            {(
              [
                ['all', 'All'],
                ['atp', 'ATP'],
                ['wta', 'WTA'],
              ] as const
            ).map(([value, label]) => (
              <button key={value} type="button" aria-pressed={futuresTour === value} onClick={() => setFuturesTour(value)} className={chipClass(futuresTour === value)}>
                {label}
              </button>
            ))}
          </div>
          {futures.length === 0 ? (
            <div className="bg-white rounded-3xl p-8 text-center border border-slate-200 text-sm text-slate-600">
              No tournament-winner markets open on Kalshi right now.
            </div>
          ) : (
            <div className="grid gap-3 md:grid-cols-2">
              {futures.map((f) => (
                <FuturesCard key={f.event} market={f} lookup={lookup} />
              ))}
            </div>
          )}
        </div>
      )}

      <p className="flex items-start gap-2 text-[11px] sm:text-xs text-slate-500 leading-relaxed">
        <Clock className="w-3.5 h-3.5 mt-0.5 shrink-0" aria-hidden="true" />
        Prices are Kalshi&apos;s live bid/ask midpoint: the cost of a contract that pays $1 if it happens, i.e. the market&apos;s
        probability. Ranks are from the ESPN ATP / WTA top 150. Estimates only, not betting advice. Please bet responsibly.
      </p>
    </div>
  );
}

/** A player name (or a "A / B" doubles pair), each linked to the player's details when we have a profile. */
function PlayerName({ name, gender, lookup }: { name: string; gender: GenderCategory; lookup: PlayerLookup | null }) {
  return name.split(' / ').map((part, i) => {
    const athlete = lookup?.(part, gender);
    return (
      <React.Fragment key={part}>
        {i > 0 && ' / '}
        {athlete && hasProfile(athlete) ? (
          <Link href={playerHref(athlete)} title={`${part}: player details`} className="hover:text-brand-pink hover:underline">
            {part}
          </Link>
        ) : (
          part
        )}
      </React.Fragment>
    );
  });
}

/** One player's row of the scoreboard: games per set (tiebreak points raised), then points in the current game. */
function SideScore({ score, side }: { score: NonNullable<KalshiTennisMatch['score']>; side: 0 | 1 }) {
  const other = side === 0 ? 1 : 0;
  const lastSet = score.sets.length - 1;
  return (
    <div className="flex shrink-0 items-center gap-1 text-sm tabular-nums">
      {score.server === side && (
        <span className="mr-0.5 h-1.5 w-1.5 rounded-full bg-brand-pink" role="img" aria-label="serving" title="Serving" />
      )}
      {score.sets.map((set, i) => {
        const current = score.game !== null && i === lastSet;
        const won = !current && set[side] > set[other];
        return (
          <span
            key={i}
            className={`w-5 text-center ${current || won ? 'font-extrabold text-slate-900' : 'font-semibold text-slate-400'}`}
          >
            <span className="sr-only">Set {i + 1}: </span>
            {set[side]}
            {score.tiebreaks[i] && !won && !current && <sup className="text-[9px]">{score.tiebreaks[i][side]}</sup>}
          </span>
        );
      })}
      {score.game && (
        <span className="ml-0.5 w-7 rounded-md bg-pink-50 py-0.5 text-center text-xs font-extrabold text-[#E02263]">
          <span className="sr-only">Game: </span>
          {score.game[side]}
        </span>
      )}
    </div>
  );
}

function MatchCard({ match, lookup }: { match: KalshiTennisMatch & { tourLabel: string }; lookup: PlayerLookup | null }) {
  const [comparing, setComparing] = useState(false);
  const comparisonId = useId();
  const final = match.state === 'final';
  const gender = marketGender(match.url);
  // One player per side in singles, two in doubles; empty until the profiles load.
  const [a = [], b = []] = lookup
    ? match.players.map((p) => p.name.split(' / ').map((name) => lookup(name, gender) ?? unknownPlayer(name, gender)))
    : [];
  const comparison =
    a.length === 1 && b.length === 1 && a[0].name !== b[0].name ? (
      <MatchComparison id={comparisonId} a={a[0]} b={b[0]} />
    ) : a.length === 2 && b.length === 2 ? (
      <DoublesComparison id={comparisonId} a={[a[0], a[1]]} b={[b[0], b[1]]} />
    ) : null;
  return (
    <article
      className={`rounded-2xl px-4 py-3 ${
        match.state === 'live' ? 'border-2 border-[#FA2E72]/60 bg-gradient-to-b from-[#FDF2F4] to-white' : 'bg-white border border-slate-100 shadow-xs'
      }`}
    >
      <div className="flex items-center justify-between gap-2 text-xs font-semibold text-slate-500">
        <span className="flex items-center gap-1.5 min-w-0">
          <Clock className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
          <span className="truncate">{formatTime(match.start)}</span>
          {match.state === 'live' && (
            <span className="shrink-0 text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full bg-brand-pink text-white">Live</span>
          )}
          {final && (
            <span className="shrink-0 text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full bg-slate-900 text-white">Final</span>
          )}
          {match.score?.note && <span className="shrink-0 capitalize">{match.score.note}</span>}
        </span>
        <a
          href={kalshiEventUrl(match.url, match.event, match.players.map((p) => p.name.split(' ').pop()).join(' vs '))}
          target="_blank"
          rel="noopener noreferrer"
          className="shrink-0 text-[11px] font-bold text-emerald-700 hover:text-emerald-900 hover:underline"
        >
          Kalshi ↗
        </a>
      </div>
      <div className="mt-1.5 divide-y divide-slate-100">
        {match.players.map((p, i) => {
          const lost = final && match.winner !== i;
          return (
            <div key={p.name} className="flex items-center gap-2.5 py-2">
              {p.flag ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={p.flag} alt={p.country ?? ''} className="w-5 h-auto rounded-sm shrink-0" loading="lazy" />
              ) : (
                <span className="w-5 shrink-0" aria-hidden="true" />
              )}
              <div className="min-w-0 flex-1">
                <div className={`flex items-center gap-1.5 min-w-0 text-sm font-bold ${lost ? 'text-slate-400' : 'text-slate-900'}`}>
                  <span className="truncate">
                    <PlayerName name={p.name} gender={gender} lookup={lookup} />
                  </span>
                  {final && match.winner === i && <Check className="w-4 h-4 shrink-0 text-emerald-600" aria-label="won" />}
                </div>
                {p.rank != null && (
                  <div className="text-[11px] font-semibold text-slate-400">
                    #{p.rank}
                    {p.points != null && ` · ${p.points.toLocaleString()} pts`}
                    {p.country && ` · ${p.country}`}
                  </div>
                )}
              </div>
              {match.score && <SideScore score={match.score} side={i as 0 | 1} />}
              {final ? (
                <span className={`w-7 shrink-0 text-right text-xs font-bold ${lost ? 'text-slate-400' : 'text-emerald-700'}`}>{lost ? 'Lost' : 'Won'}</span>
              ) : (
                <div className="w-12 text-right shrink-0">
                  <div className="text-base font-extrabold tabular-nums text-slate-900">{pct(p.prob)}</div>
                  {p.ask !== null && <div className="text-[10px] font-semibold text-slate-400 tabular-nums">Yes {Math.round(p.ask * 100)}¢</div>}
                </div>
              )}
            </div>
          );
        })}
      </div>
      {comparison && (
        <>
          <button
            type="button"
            aria-expanded={comparing}
            aria-controls={comparing ? comparisonId : undefined}
            onClick={() => setComparing((v) => !v)}
            className="flex w-full items-center justify-center gap-1.5 border-t border-slate-100 pt-3 pb-1 text-xs font-bold text-brand-pink hover:text-brand-pink-dark cursor-pointer"
          >
            <ArrowLeftRight className="w-3.5 h-3.5" aria-hidden="true" />
            {comparing ? 'Hide comparison' : 'Compare players'}
            <ChevronDown className={`w-3.5 h-3.5 transition-transform ${comparing ? 'rotate-180' : ''}`} aria-hidden="true" />
          </button>
          {comparing && comparison}
        </>
      )}
    </article>
  );
}

function FuturesCard({ market, lookup }: { market: Board['futures'][number]; lookup: PlayerLookup | null }) {
  const [all, setAll] = useState(false);
  const shown = all ? market.players : market.players.slice(0, FUTURES_SHOWN);
  const top = market.players[0]?.prob || 1;
  return (
    <article className="bg-white border border-slate-100 shadow-xs rounded-2xl px-4 py-3">
      <div className="flex items-start justify-between gap-2">
        <div className="min-w-0">
          <h3 className="text-sm font-extrabold text-slate-900">{market.title}</h3>
          {market.close && (
            <p className="text-[11px] font-medium text-slate-400">
              Settles {new Date(market.close).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' })}
            </p>
          )}
        </div>
        <a href={kalshiEventUrl(market.url, market.event, market.title)} target="_blank" rel="noopener noreferrer" className="shrink-0 text-[11px] font-bold text-emerald-700 hover:underline">
          Kalshi ↗
        </a>
      </div>
      <ul className="mt-2 flex flex-col gap-1.5">
        {shown.map((p) => (
          <li key={p.name} className="flex items-center gap-2 text-xs">
            <span className="w-36 sm:w-44 shrink-0 truncate font-semibold text-slate-700">
              <PlayerName name={p.name} gender={market.tour === 'wta' ? 'Women' : 'Men'} lookup={lookup} />
            </span>
            <span className="flex-1 h-2 rounded-full bg-slate-100 overflow-hidden" aria-hidden="true">
              <span className="block h-full rounded-full bg-emerald-500" style={{ width: `${Math.max(2, (p.prob / top) * 100)}%` }} />
            </span>
            <span className="w-10 text-right font-extrabold tabular-nums text-slate-900">{pct(p.prob)}</span>
          </li>
        ))}
      </ul>
      {market.players.length > FUTURES_SHOWN && (
        <button type="button" onClick={() => setAll((v) => !v)} className="mt-2 text-xs font-bold text-brand-pink hover:text-brand-pink-dark cursor-pointer">
          {all ? 'Show top 8' : `Show all ${market.players.length}`}
        </button>
      )}
    </article>
  );
}
