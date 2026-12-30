'use client';

import React, { createContext, useContext, useEffect, useState } from 'react';
import { Check, ChevronDown, Loader2, X } from 'lucide-react';
import type { CbbGame, KalshiGame, KalshiGameDetail } from '@/types';
import type { GamePrediction, Side } from '@/lib/cbbModel';
import type { CbbLiveScore } from '@/lib/cbbLiveScores';
import { getKalshiGameDetail, type OddsSport } from '@/lib/localDataService';
import { kalshiEventUrl } from '@/lib/kalshiPlayers';
import { teamName } from '@/components/cbb/shared';

/** The page's sport and the Kalshi data for the shown league, keyed by game id. */
export const KalshiContext = createContext<{ sport: OddsSport; games?: Record<string, KalshiGame> } | null>(null);
export const KALSHI_POLL_MS = 60_000;

/** Kalshi vs sportsbooks win-probability gap worth flagging. */
const WIN_GAP = 0.05;
/** At the sportsbooks' spread / total line, Kalshi this far from 50% is a disagreement. */
const LINE_EDGE = 0.1;

const SIDES: Side[] = ['away', 'home'];
const pct = (p: number | null | undefined) => (p == null ? '–' : `${Math.round(p * 100)}%`);
const pts = (n: number) => `${n} ${n === 1 ? 'pt' : 'pts'}`;
const other = (side: Side): Side => (side === 'home' ? 'away' : 'home');

/** Probability at x, interpolated along [x, p] points sorted by x; null outside their range. */
function probAt(points: [number, number][], x: number): number | null {
  for (let i = 0; i < points.length; i++) {
    const [px, pp] = points[i];
    if (px === x) return pp;
    if (px > x) {
      if (i === 0) return null;
      const [qx, qp] = points[i - 1];
      return qp + ((pp - qp) * (x - qx)) / (px - qx);
    }
  }
  return null;
}

/** The line where the probability crosses 50%, to the nearest half point. */
function lineAtHalf(points: [number, number][]): number | null {
  for (let i = 1; i < points.length; i++) {
    const [qx, qp] = points[i - 1];
    const [px, pp] = points[i];
    if ((qp - 0.5) * (pp - 0.5) <= 0 && qp !== pp) {
      return Math.round((qx + ((0.5 - qp) * (px - qx)) / (pp - qp)) * 2) / 2;
    }
  }
  return null;
}

interface KalshiView {
  /** Kalshi's chance the books' spread favourite covers, and Kalshi's own line. */
  spread: { fav: Side; line: number; cover: number | null; kalshi: { side: Side; line: number } | null } | null;
  total: { line: number | null; over: number | null; kalshi: number | null } | null;
  /** Pre-game only: where Kalshi and the sportsbooks disagree. */
  reasons: string[];
}

function analyse(game: CbbGame, k: KalshiGame, started: boolean): KalshiView {
  const reasons: string[] = [];
  const books = game.fair_win_prob;

  if (!started && books) {
    for (const side of SIDES) {
      const p = k[side].prob;
      if (p !== null && p - books[side] >= WIN_GAP) {
        reasons.push(
          `Kalshi gives ${teamName(game, side)} ${pct(p)} to win; sportsbooks ${pct(books[side])} (+${pts(Math.round((p - books[side]) * 100))}).`
        );
      }
    }
  }

  let spread: KalshiView['spread'] = null;
  const ladder = k.spread ?? [];
  if (ladder.length > 0) {
    const sideLine = (side: Side) => ladder.filter((r) => r[0] === side).map((r) => [r[1], r[2]] as [number, number]);
    const cs = game.consensus_spread;
    const fav: Side = cs ? (cs.home < 0 ? 'home' : 'away') : (k.home.prob ?? 0) >= (k.away.prob ?? 0) ? 'home' : 'away';
    const line = cs ? Math.abs(cs[fav]) : 0;
    const cover = cs && line > 0 ? probAt(sideLine(fav), line) : null;
    const kalshiSide = SIDES.map((side) => ({ side, line: lineAtHalf(sideLine(side)) })).find((x) => x.line !== null);
    spread = { fav, line, cover, kalshi: kalshiSide ? { side: kalshiSide.side, line: kalshiSide.line as number } : null };
    if (!started && cover !== null && Math.abs(cover - 0.5) >= LINE_EDGE) {
      reasons.push(`Kalshi gives ${teamName(game, fav)} ${pct(cover)} to cover −${line} (the sportsbooks' line).`);
    }
  }

  let total: KalshiView['total'] = null;
  if ((k.total ?? []).length > 0) {
    const line = game.consensus_total;
    const over = line !== null ? probAt(k.total ?? [], line) : null;
    total = { line, over, kalshi: lineAtHalf(k.total ?? []) };
    if (!started && over !== null && Math.abs(over - 0.5) >= LINE_EDGE) {
      reasons.push(`Kalshi has ${over > 0.5 ? 'the over' : 'the under'} at ${pct(over > 0.5 ? over : 1 - over)} on ${line} total points.`);
    }
  }

  return { spread, total, reasons };
}

/** True when Kalshi and the sportsbooks disagree on this (not yet started) game. */
export function kalshiDisagrees(game: CbbGame, k: KalshiGame | undefined, started: boolean): boolean {
  return k !== undefined && !started && analyse(game, k, started).reasons.length > 0;
}

function winnerOf(k: KalshiGame | undefined, live: CbbLiveScore | undefined): Side | null {
  if (k?.winner) return k.winner;
  return live?.state === 'final' ? live.winner : null;
}

function Row({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="flex gap-3 px-2.5 sm:px-4 py-2">
      <dt className="w-16 sm:w-20 shrink-0 text-[10px] uppercase tracking-wider font-bold text-emerald-800/70 pt-px">{label}</dt>
      <dd className="min-w-0 text-xs text-slate-600">{children}</dd>
    </div>
  );
}

function Called({ ok, label }: { ok: boolean | null; label: string }) {
  if (ok === null) return <span className="text-slate-400">{label} –</span>;
  const Icon = ok ? Check : X;
  return (
    <span className={`inline-flex items-center gap-0.5 font-bold ${ok ? 'text-emerald-700' : 'text-rose-600'}`}>
      {label}
      <Icon className="w-3.5 h-3.5" aria-label={ok ? 'right' : 'wrong'} />
    </span>
  );
}

/** Kalshi's view of one game: win prices, spread, total, title odds, result, and (on demand) chart and props. */
export function KalshiMarket({
  game,
  prediction,
  live,
  started,
}: {
  game: CbbGame;
  prediction: GamePrediction | null;
  live?: CbbLiveScore;
  started: boolean;
}) {
  const ctx = useContext(KalshiContext);
  const [open, setOpen] = useState(false);
  const k = ctx?.games?.[game.id];
  if (!ctx || !k) return null;

  const winner = winnerOf(k, live);
  const final = k.status === 'final' || live?.state === 'final';
  const inPlay = started && !final;
  if (!final && k.home.prob === null && k.away.prob === null) return null;

  const view = analyse(game, k, started);
  const books = started ? null : game.fair_win_prob;
  const pre = k.pregame ?? null;

  return (
    <section
      aria-label="Kalshi market"
      title="Kalshi prediction market: the price of a contract that pays $1 if it happens, i.e. the market's probability."
      className="mt-2 rounded-2xl border border-emerald-200 bg-emerald-50/40 overflow-hidden"
    >
      <div className="flex items-center justify-between gap-2 px-2.5 sm:px-4 py-2 border-b border-emerald-100">
        <span className="flex items-center gap-1.5 min-w-0 text-[10px] sm:text-[11px] font-extrabold uppercase tracking-wider text-emerald-800">
          <span
            className={`w-1.5 h-1.5 shrink-0 rounded-full ${final ? 'bg-slate-400' : 'bg-emerald-500 animate-pulse'}`}
            aria-hidden="true"
          />
          <span className="truncate">Kalshi · {final ? 'Final' : inPlay ? 'Live in-game' : 'Live price'}</span>
          {view.reasons.length > 0 && (
            <span className="shrink-0 normal-case tracking-normal text-[10px] font-bold px-2 py-0.5 rounded-full bg-[#FA2E72] text-white">
              Disagrees with books
            </span>
          )}
        </span>
        <a
          href={kalshiEventUrl(k.url, k.event, `${game.away.name} vs ${game.home.name}`)}
          target="_blank"
          rel="noopener noreferrer"
          className="shrink-0 text-[10px] sm:text-[11px] font-bold text-emerald-700 hover:text-emerald-900 hover:underline whitespace-nowrap"
        >
          View on Kalshi ↗
        </a>
      </div>

      {/* Win prices */}
      <div className="grid grid-cols-2 divide-x divide-emerald-100">
        {SIDES.map((side) => {
          const s = k[side];
          const book = books?.[side];
          const gap = s.prob !== null && book != null ? s.prob - book : null;
          const gapPts = gap !== null ? Math.round(Math.abs(gap) * 100) : 0;
          return (
            <div key={side} className="px-2.5 sm:px-4 py-2 min-w-0">
              <div className="flex items-center gap-1 text-xs font-bold text-slate-600 min-w-0">
                <span className="truncate">{teamName(game, side)}</span>
                {winner === side && <Check className="w-3.5 h-3.5 shrink-0 text-emerald-600" aria-label="won" />}
              </div>
              <div className="flex items-baseline gap-1.5">
                <span className="text-base sm:text-lg font-extrabold tabular-nums text-slate-900">
                  {final ? (pre ? `${side === 'home' ? Math.round(pre.home * 100) : 100 - Math.round(pre.home * 100)}%` : '–') : pct(s.prob)}
                </span>
                {final ? (
                  <span className="text-[11px] font-semibold text-slate-500">at tip-off</span>
                ) : (
                  s.ask !== null && (
                    <span className="text-[11px] font-semibold text-slate-500 tabular-nums">Yes {Math.round(s.ask * 100)}¢</span>
                  )
                )}
              </div>
              {inPlay && pre && (
                <div className="text-[10px] font-medium text-slate-500 tabular-nums">
                  Tip-off {pct(pre[side])} → now {pct(s.prob)}
                </div>
              )}
              {book != null && (
                <div
                  className={`text-[10px] tabular-nums ${
                    gap !== null && Math.abs(gap) >= WIN_GAP ? 'font-bold text-[#FA2E72]' : 'font-medium text-slate-400'
                  }`}
                >
                  Sportsbooks {pct(book)}
                  {gap !== null && gapPts > 0 && ` · ${gap > 0 ? '+' : '−'}${pts(gapPts)}`}
                </div>
              )}
            </div>
          );
        })}
      </div>

      <dl className="divide-y divide-emerald-100 border-t border-emerald-100">
        {view.reasons.length > 0 && (
          <Row label="Disagrees">
            <ul className="flex flex-col gap-0.5 font-semibold text-[#E02263]">
              {view.reasons.map((r) => (
                <li key={r}>{r}</li>
              ))}
            </ul>
          </Row>
        )}
        {view.spread && !final && (
          <Row label="Spread">
            {view.spread.cover !== null && (
              <span>
                At the books&apos; line ({teamName(game, view.spread.fav)} −{view.spread.line}), Kalshi gives{' '}
                <b className="text-slate-900">{pct(view.spread.cover)}</b> to cover.{' '}
              </span>
            )}
            {view.spread.kalshi && (
              <span>
                Kalshi&apos;s line ≈ <b className="text-slate-900">{teamName(game, view.spread.kalshi.side)} −{view.spread.kalshi.line}</b>.
              </span>
            )}
          </Row>
        )}
        {view.total && !final && (
          <Row label="Total">
            {view.total.over !== null && (
              <span>
                At the books&apos; {view.total.line}, Kalshi has the over at <b className="text-slate-900">{pct(view.total.over)}</b>.{' '}
              </span>
            )}
            {view.total.kalshi !== null && (
              <span>
                Kalshi&apos;s line ≈ <b className="text-slate-900">{view.total.kalshi}</b>.
              </span>
            )}
          </Row>
        )}
        {k.futures && (
          <Row label={k.futures.label}>
            {SIDES.filter((side) => k.futures?.[side] != null).map((side, i) => (
              <span key={side}>
                {i > 0 && ' · '}
                {teamName(game, side)} <b className="text-slate-900">{pct(k.futures?.[side])}</b>
              </span>
            ))}
          </Row>
        )}
        {final && winner && (
          <Row label="Called it?">
            <span className="flex flex-wrap gap-x-3 gap-y-0.5">
              <Called ok={pre ? pre[winner] > 0.5 : null} label="Kalshi" />
              <Called ok={game.fair_win_prob ? game.fair_win_prob[winner] > 0.5 : null} label="Sportsbooks" />
              <Called ok={prediction ? prediction.pick === winner : null} label="Our model" />
            </span>
          </Row>
        )}
      </dl>

      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        className="w-full flex items-center justify-center gap-1 px-3 py-2 border-t border-emerald-100 text-xs font-bold text-emerald-700 hover:bg-emerald-50 cursor-pointer"
      >
        {open ? 'Hide' : 'Show'} price chart{k.props > 0 ? ` & ${k.props} player props` : ''}
        <ChevronDown className={`w-4 h-4 transition-transform ${open ? 'rotate-180' : ''}`} />
      </button>
      {open && <KalshiDetail sport={ctx.sport} game={game} />}
    </section>
  );
}

function KalshiDetail({ sport, game }: { sport: OddsSport; game: CbbGame }) {
  const [detail, setDetail] = useState<KalshiGameDetail | null | undefined>(undefined);
  const [category, setCategory] = useState(0);

  useEffect(() => {
    let cancelled = false;
    getKalshiGameDetail(sport, game.id).then((d) => !cancelled && setDetail(d));
    return () => {
      cancelled = true;
    };
  }, [sport, game.id]);

  if (detail === undefined) {
    return (
      <p className="flex items-center justify-center gap-2 py-4 text-xs font-medium text-slate-500 border-t border-emerald-100">
        <Loader2 className="w-4 h-4 animate-spin text-emerald-600" aria-hidden="true" />
        Loading from Kalshi…
      </p>
    );
  }
  if (detail === null) {
    return <p className="py-4 text-center text-xs text-slate-500 border-t border-emerald-100">Couldn&apos;t load Kalshi details.</p>;
  }

  const props = detail.props[Math.min(category, detail.props.length - 1)];
  return (
    <div className="flex flex-col gap-3 px-2.5 sm:px-4 py-3 border-t border-emerald-100 bg-white/60">
      <PriceChart game={game} detail={detail} />
      {detail.props.length > 0 && props && (
        <div className="flex flex-col gap-2">
          <div className="flex gap-1.5 overflow-x-auto scrollbar-hide" role="group" aria-label="Player prop type">
            {detail.props.map((c, i) => (
              <button
                key={c.category}
                type="button"
                aria-pressed={props === c}
                onClick={() => setCategory(i)}
                className={`shrink-0 px-3 py-1.5 rounded-full text-[11px] font-bold border cursor-pointer ${
                  props === c ? 'bg-emerald-700 text-white border-transparent' : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-50'
                }`}
              >
                {c.category}
              </button>
            ))}
          </div>
          <ul className="max-h-72 overflow-y-auto divide-y divide-slate-100 rounded-xl border border-slate-200 bg-white">
            {props.players.map((p) => (
              <li key={p.name} className="flex flex-col sm:flex-row sm:items-center gap-1 sm:gap-3 px-3 py-2">
                <span className="sm:w-40 shrink-0 text-xs font-bold text-slate-800 truncate">{p.name}</span>
                <span className="flex flex-wrap gap-1.5">
                  {p.lines.map(([label, , prob]) => (
                    <span key={label} className="text-[11px] tabular-nums px-2 py-0.5 rounded-full bg-slate-100 text-slate-700">
                      {label} <b className="text-slate-900">{pct(prob)}</b>
                    </span>
                  ))}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
    </div>
  );
}

/** Home win probability over time: hourly before tip-off, by the minute during the game. */
function PriceChart({ game, detail }: { game: CbbGame; detail: KalshiGameDetail }) {
  const points = [...detail.history, ...detail.live];
  if (points.length < 2) {
    return <p className="text-xs text-slate-500">Not enough trading yet to chart the price.</p>;
  }
  const W = 300;
  const H = 90;
  const t0 = points[0][0];
  const t1 = points[points.length - 1][0];
  const x = (t: number) => ((t - t0) / Math.max(1, t1 - t0)) * W;
  // Zoom to the traded range (at least 20 points tall) so moves are visible.
  const probs = points.map((pt) => pt[1]);
  const mid = (Math.min(...probs) + Math.max(...probs)) / 2;
  const half = Math.max(0.1, (Math.max(...probs) - Math.min(...probs)) / 2 + 0.03);
  const lo = Math.max(0, Math.min(mid - half, 1 - 2 * half));
  const hi = Math.min(1, lo + 2 * half);
  const y = (p: number) => H - ((p - lo) / (hi - lo)) * H;
  const path = points.map(([t, p], i) => `${i ? 'L' : 'M'}${x(t).toFixed(1)},${y(p).toFixed(1)}`).join(' ');
  const tip = detail.tipoff >= t0 && detail.tipoff <= t1 ? x(detail.tipoff) : null;
  const home = teamName(game, 'home');
  const first = points[0][1];
  const last = points[points.length - 1][1];

  return (
    <figure className="flex flex-col gap-1">
      <figcaption className="flex items-baseline justify-between gap-2 text-[11px] text-slate-500">
        <span>
          <b className="text-slate-800">{home}</b> win chance on Kalshi
        </span>
        <span className="tabular-nums">
          {pct(first)} → <b className="text-slate-900">{pct(last)}</b> ({teamName(game, other('home'))} {pct(1 - last)})
        </span>
      </figcaption>
      <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" className="w-full h-24 overflow-visible" role="img" aria-label={`${home} win chance from ${pct(first)} to ${pct(last)}`}>
        {lo < 0.5 && hi > 0.5 && (
          <line x1="0" x2={W} y1={y(0.5)} y2={y(0.5)} stroke="#cbd5e1" strokeDasharray="3 3" vectorEffect="non-scaling-stroke" />
        )}
        {tip !== null && (
          <line x1={tip} x2={tip} y1="0" y2={H} stroke="#FA2E72" strokeDasharray="2 3" vectorEffect="non-scaling-stroke" />
        )}
        <path d={path} fill="none" stroke="#047857" strokeWidth="2" vectorEffect="non-scaling-stroke" />
      </svg>
      <div className="flex justify-between text-[10px] text-slate-400">
        <span>{detail.history.length > 0 ? 'Before tip-off (hourly)' : 'Tip-off'}</span>
        {tip !== null && detail.live.length > 0 && <span className="text-[#FA2E72] font-semibold">Tip-off · in-game by the minute</span>}
        <span className="tabular-nums">
          {pct(lo)}–{pct(hi)} scale{lo < 0.5 && hi > 0.5 ? ' · 50% dashed' : ''}
        </span>
      </div>
    </figure>
  );
}

/** Finished games with a Kalshi tip-off price: how often Kalshi, the sportsbooks and our model picked the winner. */
export function KalshiScorecard({
  games,
}: {
  games: { game: CbbGame; live?: CbbLiveScore; prediction: GamePrediction | null }[];
}) {
  const ctx = useContext(KalshiContext);
  const rows = games.flatMap(({ game, live, prediction }) => {
    const k = ctx?.games?.[game.id];
    const winner = winnerOf(k, live);
    return k?.pregame && winner ? [{ game, k, winner, prediction }] : [];
  });
  if (rows.length === 0) return null;

  const tally = (ok: (r: (typeof rows)[number]) => boolean | null) => {
    const judged = rows.map(ok).filter((v): v is boolean => v !== null);
    return { right: judged.filter(Boolean).length, of: judged.length };
  };
  const scores = [
    { label: 'Kalshi', ...tally((r) => (r.k.pregame ? r.k.pregame[r.winner] > 0.5 : null)) },
    { label: 'Sportsbooks', ...tally((r) => (r.game.fair_win_prob ? r.game.fair_win_prob[r.winner] > 0.5 : null)) },
    { label: 'Our model', ...tally((r) => (r.prediction ? r.prediction.pick === r.winner : null)) },
  ];
  const best = Math.max(...scores.map((s) => (s.of ? s.right / s.of : 0)));

  return (
    <section aria-label="Who called the winners" className="rounded-2xl border border-emerald-200 bg-emerald-50/40 px-4 py-3">
      <p className="text-[11px] font-extrabold uppercase tracking-wider text-emerald-800">
        Who called the winners · {rows.length} finished {rows.length === 1 ? 'game' : 'games'} on Kalshi
      </p>
      <div className="mt-2 grid grid-cols-3 gap-2">
        {scores.map((s) => (
          <div key={s.label} className="rounded-xl bg-white border border-emerald-100 px-3 py-2">
            <div className="text-[11px] font-bold text-slate-500">{s.label}</div>
            <div className={`text-lg font-extrabold tabular-nums ${s.of && s.right / s.of === best ? 'text-emerald-700' : 'text-slate-900'}`}>
              {s.right}/{s.of}
            </div>
          </div>
        ))}
      </div>
      <p className="mt-2 text-[10px] text-slate-500">
        A call is the side each one made the favourite: Kalshi in the hour before tip-off, the sportsbooks&apos; pre-game odds, and our
        model&apos;s pick.
      </p>
    </section>
  );
}
