'use client';

import React, { createContext, useContext, useEffect, useMemo, useState } from 'react';
import { ChevronDown, Clock, Info, Loader2, Lock, Search, AlertTriangle, RefreshCw } from 'lucide-react';
import { AdminAuthError, getCollegeBasketball, getKalshiPrices, getProOdds, refreshOdds, type OddsSport } from '@/lib/localDataService';
import { useSports, type GenderType } from '@/context/SportsContext';
import {
  findRecordOddsMismatch,
  modelSettingsFor,
  predictGame,
  type GamePrediction,
  type RecordOddsMismatch,
  type Side,
} from '@/lib/cbbModel';
import { TeamLogo, describeLeans, formatOdds, formatSpread, teamName, type LeanItem } from '@/components/cbb/shared';
import { PredictionPanel, AnalysisTable } from '@/components/cbb/PredictionPanel';
import { TopLeans } from '@/components/cbb/TopLeans';
import { OddsAlertsView } from '@/components/cbb/OddsAlertsView';
import { useCbbLiveScores } from '@/hooks/useCbbLiveScores';
import { useCbbFinishedGames } from '@/hooks/useCbbFinishedGames';
import {
  findEspnGame,
  findScore,
  formatEspnDay,
  recentEspnDays,
  scoreboardSlug,
  upcomingEspnDays,
  type CbbLiveScore,
  type EspnCbbGame,
} from '@/lib/cbbLiveScores';
import type { CbbGame, CbbGameSide, CbbLeague, CbbPrice, CbbTeam, CollegeBasketballData, KalshiGame, KalshiPrices } from '@/types';

// Odds API only lists games that haven't finished, but this page reads a snapshot,
// so games that tipped off long ago are almost certainly over.
const HIDE_GAMES_STARTED_HOURS_AGO = 4;
/** Eastern days (today onward) of ESPN games listed under "More games without betting lines". */
const UPCOMING_ESPN_DAYS = 3;
const STANDINGS_PAGE_SIZE = 50;
/** The odds pull runs once a day (.github/workflows/college_basketball_odds.yml), so older than this is stale. */
const ODDS_STALE_HOURS = 20;

const formatTipoff = (iso: string) =>
  new Date(iso).toLocaleString(undefined, {
    weekday: 'short',
    month: 'short',
    day: 'numeric',
    hour: 'numeric',
    minute: '2-digit',
    timeZoneName: 'short',
  });

function timeAgo(iso: string | null | undefined, now: number): string {
  if (!iso) return 'never';
  const mins = Math.round((now - new Date(iso).getTime()) / 60000);
  if (mins < 1) return 'just now';
  if (mins < 60) return `${mins} min ago`;
  const hours = Math.round(mins / 60);
  if (hours < 48) return `${hours} hr ago`;
  return `${Math.round(hours / 24)} days ago`;
}

const StreakBadge = ({ streak }: { streak?: string | null }) => {
  if (!streak || streak === '-') return null;
  const won = streak.startsWith('W');
  return (
    <span
      className={`text-[10px] font-bold px-1.5 py-0.5 rounded-md ${
        won ? 'bg-emerald-50 text-emerald-700' : 'bg-rose-50 text-rose-700'
      }`}
    >
      {streak}
    </span>
  );
};

const other = (side: 'home' | 'away') => (side === 'home' ? 'away' : 'home');
/** Record win %: 4-1 -> "80%". */
const recordPct = (p: number) => `${Math.round(p * 100)}%`;

// Team rows: Team, plus Score once ESPN has a live or final score. The odds sit in their own frame.
const TEAM_GRID = 'grid grid-cols-[minmax(0,1fr)] gap-2 sm:gap-4';
const TEAM_GRID_SCORED = 'grid grid-cols-[minmax(0,1fr)_3rem] sm:grid-cols-[minmax(0,1fr)_4rem] gap-2 sm:gap-4';
// Pre-match odds frame: Team | Spread | Moneyline | Total. Tighter on phones so the team name keeps its room.
const ODDS_GRID =
  'grid grid-cols-[minmax(0,1fr)_3rem_3.75rem_3.75rem] sm:grid-cols-[minmax(0,1fr)_5rem_6.5rem_6rem] gap-1.5 sm:gap-4 items-center';

type ScoreTone = 'lead' | 'trail' | 'win' | 'lose' | 'even';

const SCORE_TONE_CLASS: Record<ScoreTone, string> = {
  lead: 'text-[#FA2E72]',
  trail: 'text-slate-900',
  win: 'text-slate-900',
  lose: 'text-slate-400',
  even: 'text-slate-900',
};

function scoreTone(live: CbbLiveScore, side: 'home' | 'away'): ScoreTone {
  if (live.state === 'final') return live.winner === null ? 'even' : live.winner === side ? 'win' : 'lose';
  const mine = live[side] ?? 0;
  const theirs = live[other(side)] ?? 0;
  return mine > theirs ? 'lead' : mine < theirs ? 'trail' : 'even';
}

/** True on the tennis page: cards show players (rank, points, country) instead of teams. */
const PlayersContext = createContext(false);
/** Kalshi markets for the shown league, keyed by game id. */
const KalshiContext = createContext<Record<string, KalshiGame> | undefined>(undefined);
const KALSHI_POLL_MS = 60_000;
/** Kalshi vs sportsbooks gap (win probability) worth highlighting. */
const KALSHI_GAP = 0.05;

function TeamRow({
  side,
  venue,
  mismatch = false,
  live,
}: {
  side: CbbGameSide;
  venue: 'home' | 'away';
  /** Records and moneyline disagree: better record is the underdog, worse record the favourite. */
  mismatch?: boolean;
  /** Live or final score from ESPN; adds the Score column. */
  live?: CbbLiveScore;
}) {
  const players = useContext(PlayersContext);
  const name = side.short_name || side.name;
  const score = live ? live[venue] : null;
  // Tennis shows the player's ranking where team sports show the win–loss record.
  const tag = players ? (side.rank != null ? `#${side.rank}` : null) : side.record;
  return (
    <div
      className={`${live ? TEAM_GRID_SCORED : TEAM_GRID} items-center py-2.5 ${
        mismatch ? '-mx-2 px-2 rounded-xl bg-red-50' : ''
      }`}
    >
      <div className="flex items-center gap-2.5 sm:gap-3 min-w-0">
        <TeamLogo src={side.logo} name={name} />
        <div className="min-w-0">
          <div className="flex items-center gap-1.5 min-w-0">
            <span className="font-bold text-slate-900 text-sm sm:text-base truncate">{name}</span>
            {tag && (
              // With a score column, phones show the record on the second line instead.
              <span className={`text-xs sm:text-sm font-bold text-slate-500 shrink-0 ${live ? 'hidden sm:inline' : ''}`}>
                ({tag})
              </span>
            )}
            {mismatch && (
              <span className="shrink-0 text-[9px] sm:text-[10px] font-extrabold uppercase tracking-wider px-1.5 py-0.5 rounded-md bg-red-600 text-white">
                Mismatch
              </span>
            )}
          </div>
          <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 mt-0.5 text-[11px] text-slate-500 font-medium">
            {players ? (
              side.team_id ? (
                <>
                  {live && tag && <span className="sm:hidden font-bold text-slate-600">{tag}</span>}
                  {side.points != null && <span>{side.points.toLocaleString()} pts</span>}
                  {side.conference && <span>• {side.conference}</span>}
                </>
              ) : (
                <span>Unranked (outside the top 150)</span>
              )
            ) : side.team_id ? (
              <>
                {live && side.record && <span className="sm:hidden font-bold text-slate-600">{side.record}</span>}
                <span>
                  {venue === 'home' ? 'Home' : 'Away'} {side.venue_record ?? '—'}
                </span>
                {side.conference && <span className="hidden sm:inline">• {side.conference}</span>}
                <StreakBadge streak={side.streak} />
              </>
            ) : (
              <span className="text-amber-600">No record found for “{side.name}”</span>
            )}
          </div>
        </div>
      </div>

      {live && (
        <div className="text-center">
          {/* Keyed by score so the flash replays on every change. */}
          <span
            key={score ?? 'none'}
            className={`inline-block px-1 rounded-md text-base sm:text-xl font-extrabold tabular-nums ${
              SCORE_TONE_CLASS[scoreTone(live, venue)]
            } ${live.changed ? 'animate-score-flash' : ''}`}
          >
            {score ?? '–'}
          </span>
        </div>
      )}

    </div>
  );
}

/** Best price among the books quoting the consensus total, for one side of it. */
function bestTotalPrice(game: CbbGame, side: 'over' | 'under'): number | null {
  const prices = game.books
    .map((b) => b.total?.[side])
    .filter((t): t is CbbPrice => !!t && t.point === game.consensus_total)
    .map((t) => t.price);
  return prices.length > 0 ? Math.max(...prices) : null;
}

/**
 * Spread, moneyline and total in one frame, labelled as pre-match: these lines are set before tip-off and
 * never move during the game. `locked`: the game has started, so they're greyed out.
 */
function PreMatchOdds({ game, locked }: { game: CbbGame; locked: boolean }) {
  const players = useContext(PlayersContext);
  const total = game.consensus_total;
  if (!game.consensus_spread && !game.best_moneyline.away && !game.best_moneyline.home && total === null) return null;

  const value = `font-extrabold text-[13px] sm:text-base tabular-nums ${locked ? 'text-slate-400' : 'text-slate-900'}`;
  const sub = `text-[10px] font-medium truncate ${locked ? 'text-slate-300' : 'text-slate-400'}`;
  const StatusIcon = locked ? Lock : Clock;

  return (
    <section
      aria-label="Pre-match odds"
      title="Odds set before the game. They do not update during play."
      className={`mt-3 rounded-2xl border border-slate-200 overflow-hidden ${locked ? 'bg-slate-50/60' : 'bg-white'}`}
    >
      <div className="flex items-center justify-between gap-2 px-2.5 sm:px-4 py-2 bg-slate-50 border-b border-slate-200">
        <span className="flex items-center gap-1.5 text-[10px] sm:text-[11px] font-extrabold uppercase tracking-wider text-slate-700">
          <StatusIcon className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
          Pre-match odds
        </span>
        <span className="text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full bg-white border border-slate-200 text-slate-500 whitespace-nowrap">
          {locked ? 'Locked at tip-off · Not live' : 'Not live'}
        </span>
      </div>

      <div className="px-2.5 sm:px-4 pb-1">
        <div className={`${ODDS_GRID} pt-2 text-[10px] uppercase tracking-wider font-bold text-slate-400`}>
          <span>{players ? 'Player' : 'Team'}</span>
          <span className="text-center">Spread</span>
          <span className="text-center">
            <span className="sm:hidden">ML</span>
            <span className="hidden sm:inline">Moneyline</span>
          </span>
          <span className="text-center">
            <span className="sm:hidden">O/U</span>
            <span className="hidden sm:inline">Total</span>
          </span>
        </div>
        <div className="divide-y divide-slate-100">
          {(['away', 'home'] as const).map((side) => {
            const ml = game.best_moneyline[side];
            const ou = side === 'away' ? 'over' : 'under';
            const ouPrice = total !== null ? bestTotalPrice(game, ou) : null;
            return (
              <div key={side} className={`${ODDS_GRID} py-2`}>
                <div className="flex items-center gap-2 min-w-0">
                  <TeamLogo src={game[side].logo} name={teamName(game, side)} size={20} />
                  <span className="text-xs sm:text-sm font-bold text-slate-700 truncate">{teamName(game, side)}</span>
                </div>
                <div className="text-center">
                  <div className={value}>{formatSpread(game.consensus_spread?.[side])}</div>
                </div>
                <div className="text-center min-w-0">
                  <div className={value}>{formatOdds(ml?.price)}</div>
                  {ml && <div className={sub}>{ml.book}</div>}
                </div>
                <div className="text-center min-w-0">
                  <div className={`${value} whitespace-nowrap`}>{total !== null ? `${ou === 'over' ? 'O' : 'U'} ${total}` : '—'}</div>
                  {ouPrice !== null && <div className={sub}>{formatOdds(ouPrice)}</div>}
                </div>
              </div>
            );
          })}
        </div>
      </div>
    </section>
  );
}

/** `muted`: the game has started, so every price here is a stale pre-game line and is greyed out. */
function BooksTable({ game, muted = false }: { game: CbbGame; muted?: boolean }) {
  const prices = (side: 'home' | 'away') =>
    game.books.map((b) => b.moneyline?.[side]).filter((p): p is number => typeof p === 'number');
  const awayPrices = prices('away');
  const homePrices = prices('home');
  const best = { away: Math.max(...awayPrices), home: Math.max(...homePrices) };
  const worst = { away: Math.min(...awayPrices), home: Math.min(...homePrices) };
  const away = teamName(game, 'away');
  const home = teamName(game, 'home');

  const mlClass = (price: number | undefined, side: 'home' | 'away') => {
    if (price === undefined || best[side] === worst[side]) return '';
    if (price === best[side]) return 'font-extrabold text-emerald-700';
    if (price === worst[side]) return 'font-semibold text-rose-600';
    return '';
  };

  return (
    <div className="flex flex-col gap-2">
      <div className={`overflow-x-auto -mx-4 sm:mx-0 px-4 sm:px-0 ${muted ? 'opacity-50 grayscale' : ''}`}>
        <table className="w-full text-xs sm:text-sm min-w-[560px]">
          <thead>
            <tr className="text-[10px] uppercase tracking-wider text-slate-400 text-left">
              <th className="py-2 pr-3 font-bold sticky left-0 z-10 bg-white">Sportsbook</th>
              <th className="py-2 px-2 font-bold text-center">{away} ML</th>
              <th className="py-2 px-2 font-bold text-center">{home} ML</th>
              <th className="py-2 px-2 font-bold text-center">{away} spread</th>
              <th className="py-2 px-2 font-bold text-center">{home} spread</th>
              <th className="py-2 pl-2 font-bold text-center">Total (O / U)</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {game.books.map((b) => (
              <tr key={b.key} className="text-slate-700">
                <td className="py-2 pr-3 font-semibold text-slate-900 whitespace-nowrap sticky left-0 z-10 bg-white shadow-[6px_0_6px_-6px_rgba(15,23,42,0.12)] sm:shadow-none">
                  {b.title}
                </td>
                <td className={`py-2 px-2 text-center tabular-nums ${mlClass(b.moneyline?.away, 'away')}`}>
                  {formatOdds(b.moneyline?.away)}
                </td>
                <td className={`py-2 px-2 text-center tabular-nums ${mlClass(b.moneyline?.home, 'home')}`}>
                  {formatOdds(b.moneyline?.home)}
                </td>
                <td className="py-2 px-2 text-center whitespace-nowrap tabular-nums">
                  {b.spread ? `${formatSpread(b.spread.away.point)} (${formatOdds(b.spread.away.price)})` : '—'}
                </td>
                <td className="py-2 px-2 text-center whitespace-nowrap tabular-nums">
                  {b.spread ? `${formatSpread(b.spread.home.point)} (${formatOdds(b.spread.home.price)})` : '—'}
                </td>
                <td className="py-2 pl-2 text-center whitespace-nowrap tabular-nums">
                  {b.total
                    ? `${b.total.over.point ?? '—'} (${formatOdds(b.total.over.price)} / ${formatOdds(b.total.under.price)})`
                    : '—'}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {muted ? (
        <p className="text-[11px] text-slate-400">
          Pre-game prices. The game has started, so these lines can no longer be bet.
        </p>
      ) : (
        <p className="text-[11px] text-slate-400">
          Moneyline: <span className="font-bold text-emerald-700">green</span> = best price for that team,{' '}
          <span className="font-bold text-rose-600">red</span> = worst. Always take the best number available.
        </p>
      )}
    </div>
  );
}

/** Game status from ESPN: live clock, final, or postponed. The odds stay the pre-game snapshot. */
function LiveStatus({ live }: { live: CbbLiveScore }) {
  const badgeClass = 'flex items-center gap-1 text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full whitespace-nowrap';
  return (
    <span className="flex flex-wrap items-center gap-x-2 gap-y-1">
      {live.state === 'live' ? (
        <>
          <span className={`${badgeClass} bg-[#FA2E72] text-white`}>
            <span className="relative flex h-1.5 w-1.5">
              <span className="animate-ping absolute inline-flex h-full w-full rounded-full bg-white opacity-75" />
              <span className="relative inline-flex rounded-full h-1.5 w-1.5 bg-white" />
            </span>
            Live
          </span>
          {live.status && <span className="text-[11px] font-bold text-[#FA2E72] whitespace-nowrap">{live.status}</span>}
        </>
      ) : (
        <span className={`${badgeClass} ${live.state === 'final' ? 'bg-slate-900 text-white' : 'bg-slate-100 text-slate-600'}`}>
          {live.status || (live.state === 'final' ? 'Final' : 'Not played')}
        </span>
      )}
    </span>
  );
}

interface Upset {
  /** live: the underdog is leading; final: the underdog won. */
  kind: 'live' | 'final';
  underdog: Side;
}

/** The betting favorite trailing (live) or beaten (final). Null without a market favorite or a score. */
function findUpset(prediction: GamePrediction | null, live: CbbLiveScore | undefined): Upset | null {
  const marketHome = prediction?.marketHomeProb ?? null;
  if (marketHome === null || marketHome === 0.5 || !live) return null;
  const favorite: Side = marketHome > 0.5 ? 'home' : 'away';
  const underdog: Side = favorite === 'home' ? 'away' : 'home';
  if (live.state === 'final') return live.winner === underdog ? { kind: 'final', underdog } : null;
  const [dog, fav] = [live[underdog], live[favorite]];
  return live.state === 'live' && dog !== null && fav !== null && dog > fav ? { kind: 'live', underdog } : null;
}

function UpsetBadge({ game, upset }: { game: CbbGame; upset: Upset }) {
  const dog = teamName(game, upset.underdog);
  return (
    <span className="w-fit max-w-full truncate text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full bg-amber-100 text-amber-800">
      {upset.kind === 'final' ? `Upset · ${dog} beat the favorite` : `Upset alert · ${dog} leads`}
    </span>
  );
}

function GameCard({
  game,
  prediction,
  started,
  live,
}: {
  game: CbbGame;
  prediction: GamePrediction | null;
  started: boolean;
  /** ESPN score once the game has tipped off. */
  live?: CbbLiveScore;
}) {
  const players = useContext(PlayersContext);
  const mismatch = findRecordOddsMismatch(game);
  const upset = findUpset(prediction, live);
  const [showPrediction, setShowPrediction] = useState(false);
  const [showAnalysis, setShowAnalysis] = useState(false);
  const [showBooks, setShowBooks] = useState(false);
  // Postponed / cancelled games have a status but no score worth a column.
  const scored = live && live.state !== 'off' ? live : undefined;
  const isLive = live?.state === 'live';
  // Once the game tips off, the lines on this card are a stale pre-game snapshot.
  const linesMuted = started || live !== undefined;

  const toggleClass =
    '-ml-1 flex items-center gap-1 py-1.5 px-1 rounded-lg text-xs font-bold text-[#FA2E72] hover:text-[#E02263] active:bg-pink-50 cursor-pointer';

  return (
    <article
      id={`game-${game.id}`}
      className={`scroll-mt-20 md:scroll-mt-4 rounded-3xl p-4 sm:p-5 ${
        isLive
          ? 'border-2 border-[#FA2E72]/60 bg-gradient-to-b from-[#FDF2F4] via-white to-white shadow-[0_12px_32px_-16px_rgba(250,46,114,0.55)]'
          : 'bg-white border border-slate-100 shadow-xs'
      }`}
    >
      <div className="flex items-start sm:items-center justify-between gap-3 mb-1">
        <div className="flex flex-col sm:flex-row sm:items-center gap-1.5 sm:gap-2 min-w-0 text-xs font-semibold text-slate-500">
          <span className="flex items-center gap-1.5 whitespace-nowrap">
            <Clock className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
            {formatTipoff(game.commence_time)}
          </span>
          {players && game.tournament && (
            <span className="w-fit text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full bg-slate-100 text-slate-600 whitespace-nowrap">
              {game.tournament}
            </span>
          )}
          {live ? (
            <LiveStatus live={live} />
          ) : (
            started && (
              <span className="w-fit text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full bg-amber-50 text-amber-700 whitespace-nowrap">
                Started
              </span>
            )
          )}
          {upset && <UpsetBadge game={game} upset={upset} />}
        </div>
      </div>

      <div className="mt-2">
        <div className="min-w-0">
          {scored && (
            <div className={`${TEAM_GRID_SCORED} text-[10px] uppercase tracking-wider font-bold text-slate-400`}>
              <span>{players ? 'Player' : 'Team'}</span>
              <span className="text-center">{players ? 'Sets' : 'Score'}</span>
            </div>
          )}
          <div className="divide-y divide-slate-100">
            {(['away', 'home'] as const).map((side) => (
              <TeamRow
                key={side}
                side={game[side]}
                venue={side}
                mismatch={mismatch !== null}
                live={scored}
              />
            ))}
          </div>
        </div>
      </div>

      <PreMatchOdds game={game} locked={linesMuted} />
      <KalshiMarket game={game} started={linesMuted} />

      {mismatch && (
        <p className="mt-2 flex items-start gap-1.5 text-xs font-semibold text-red-700 bg-red-50 border border-red-100 rounded-xl px-3 py-2">
          <AlertTriangle className="w-3.5 h-3.5 mt-px shrink-0" aria-hidden="true" />
          {mismatch.kind === 'rank' && mismatch.rank ? (
            <span>
              Mismatch: {teamName(game, mismatch.side)} is ranked higher (#{mismatch.rank[mismatch.side]}) but is the
              underdog ({formatOdds(mismatch.price[mismatch.side])}); {teamName(game, other(mismatch.side))} is ranked lower
              (#{mismatch.rank[other(mismatch.side)]}) but is the favourite ({formatOdds(mismatch.price[other(mismatch.side)])}).
            </span>
          ) : (
            <span>
              Mismatch: {teamName(game, mismatch.side)} has the better record ({recordPct(mismatch.winPct[mismatch.side])}) but
              is the underdog ({formatOdds(mismatch.price[mismatch.side])}); {teamName(game, other(mismatch.side))} has the
              worse record ({recordPct(mismatch.winPct[other(mismatch.side)])}) but is the favourite (
              {formatOdds(mismatch.price[other(mismatch.side)])}).
            </span>
          )}
        </p>
      )}

      <div className="mt-2 flex flex-wrap items-center gap-x-5">
        {prediction && (
          <button onClick={() => setShowPrediction((v) => !v)} aria-expanded={showPrediction} className={toggleClass}>
            {showPrediction ? 'Show less' : 'Show more'}
            <ChevronDown className={`w-4 h-4 transition-transform ${showPrediction ? 'rotate-180' : ''}`} />
          </button>
        )}
        {prediction && prediction.factors.length > 0 && (
          <button onClick={() => setShowAnalysis((v) => !v)} aria-expanded={showAnalysis} className={toggleClass}>
            {showAnalysis ? 'Hide' : 'Show'} {players ? 'analysis' : 'win–loss analysis'}
            <ChevronDown className={`w-4 h-4 transition-transform ${showAnalysis ? 'rotate-180' : ''}`} />
          </button>
        )}
        {game.books.length > 0 && (
          <button onClick={() => setShowBooks((v) => !v)} aria-expanded={showBooks} className={toggleClass}>
            {showBooks ? 'Hide' : 'Compare'} {game.books.length} sportsbooks
            <ChevronDown className={`w-4 h-4 transition-transform ${showBooks ? 'rotate-180' : ''}`} />
          </button>
        )}
      </div>

      {showPrediction && prediction && (
        <div className="mt-3">
          <PredictionPanel game={game} prediction={prediction} started={started} />
        </div>
      )}
      {showAnalysis && prediction && (
        <div className="mt-3 pt-3 border-t border-slate-100">
          <AnalysisTable game={game} prediction={prediction} />
        </div>
      )}
      {showBooks && (
        <div className="mt-3 pt-3 border-t border-slate-100">
          <BooksTable game={game} muted={linesMuted} />
        </div>
      )}
    </article>
  );
}

const probPct = (p: number | null | undefined) => (p == null ? '–' : `${Math.round(p * 100)}%`);

/** Live Kalshi prices next to the pre-match lines; before tip-off, also how far they sit from the sportsbooks. */
function KalshiMarket({ game, started }: { game: CbbGame; started: boolean }) {
  const market = useContext(KalshiContext)?.[game.id];
  if (!market || (market.home.prob === null && market.away.prob === null)) return null;
  const books = started ? null : game.fair_win_prob;

  return (
    <section
      aria-label="Kalshi market"
      title="Kalshi prediction-market price: what a $1-if-they-win contract costs. Updates every minute."
      className="mt-2 rounded-2xl border border-emerald-200 bg-emerald-50/40 overflow-hidden"
    >
      <div className="flex items-center justify-between gap-2 px-2.5 sm:px-4 py-2 border-b border-emerald-100">
        <span className="flex items-center gap-1.5 text-[10px] sm:text-[11px] font-extrabold uppercase tracking-wider text-emerald-800">
          <span className="w-1.5 h-1.5 rounded-full bg-emerald-500 animate-pulse" aria-hidden="true" />
          Kalshi · Live price
        </span>
        <a
          href={market.url}
          target="_blank"
          rel="noopener noreferrer"
          className="text-[10px] sm:text-[11px] font-bold text-emerald-700 hover:text-emerald-900 hover:underline whitespace-nowrap"
        >
          View on Kalshi ↗
        </a>
      </div>
      <div className="grid grid-cols-2 divide-x divide-emerald-100">
        {(['away', 'home'] as const).map((side) => {
          const k = market[side];
          const book = books?.[side];
          const gap = k.prob !== null && book != null ? k.prob - book : null;
          const flagged = gap !== null && Math.abs(gap) >= KALSHI_GAP;
          return (
            <div key={side} className="px-2.5 sm:px-4 py-2 min-w-0">
              <div className="text-xs font-bold text-slate-600 truncate">{teamName(game, side)}</div>
              <div className="flex items-baseline gap-1.5">
                <span className="text-base sm:text-lg font-extrabold tabular-nums text-slate-900">{probPct(k.prob)}</span>
                {k.ask !== null && (
                  <span className="text-[11px] font-semibold text-slate-500 tabular-nums">Yes {Math.round(k.ask * 100)}¢</span>
                )}
              </div>
              {book != null && (
                <div className={`text-[10px] tabular-nums ${flagged ? 'font-bold text-[#FA2E72]' : 'font-medium text-slate-400'}`}>
                  Sportsbooks {probPct(book)}
                  {gap !== null && Math.round(Math.abs(gap) * 100) > 0 && ` · ${gap > 0 ? '+' : '−'}${Math.round(Math.abs(gap) * 100)} ${Math.round(Math.abs(gap) * 100) === 1 ? 'pt' : 'pts'}`}
                </div>
              )}
            </div>
          );
        })}
      </div>
    </section>
  );
}

/** A finished game that wasn't on the odds board: teams, final score, records after the game. */
function ResultCard({ game, teamsById }: { game: EspnCbbGame; teamsById: Map<string, CbbTeam> }) {
  const rows = (['away', 'home'] as const).map((side) => {
    const espnTeam = side === 'home' ? game.homeTeam : game.awayTeam;
    // Prefer the page's own team data so names and logos match the odds cards.
    const known = teamsById.get(side === 'home' ? game.homeId : game.awayId);
    return {
      side,
      name: known?.short_name || espnTeam.shortName || known?.name || 'TBD',
      logo: known?.logo || espnTeam.logo,
      record: espnTeam.record ?? known?.record ?? null,
      score: game[side],
    };
  });

  return (
    <article className="bg-white border border-slate-100 rounded-2xl shadow-xs px-4 py-3">
      <div className="flex items-center justify-between gap-2 text-xs font-semibold text-slate-500">
        <span
          className={`text-[10px] font-bold uppercase tracking-wide px-2 py-0.5 rounded-full whitespace-nowrap ${
            game.state === 'pre' ? 'bg-slate-100 text-slate-600' : game.state === 'live' ? 'bg-brand-pink text-white' : 'bg-slate-900 text-white'
          }`}
        >
          {game.state === 'pre' ? 'No lines yet' : game.status || 'Final'}
        </span>
        <span className="flex items-center gap-1.5 whitespace-nowrap">
          <Clock className="w-3.5 h-3.5 shrink-0" aria-hidden="true" />
          {formatTipoff(game.startsAt)}
        </span>
      </div>
      <div className="mt-1 divide-y divide-slate-100">
        {rows.map((r) => {
          const lost = game.winner !== null && game.winner !== r.side;
          const tone = lost ? 'text-slate-400' : 'text-slate-900';
          return (
            <div key={r.side} className="flex items-center gap-2.5 py-2">
              <TeamLogo src={r.logo} name={r.name} size={28} />
              <span className={`min-w-0 truncate text-sm font-bold ${tone}`}>{r.name}</span>
              {r.record && <span className="shrink-0 text-xs font-semibold text-slate-400">({r.record})</span>}
              {game.state !== 'pre' && (
                <span className={`ml-auto pl-2 text-lg font-extrabold tabular-nums ${tone}`}>{r.score ?? '–'}</span>
              )}
            </div>
          );
        })}
      </div>
    </article>
  );
}

function OddsFreshness({ league, now }: { league: CbbLeague; now: number }) {
  if (!league.odds_updated_at) return null;
  const ageHours = (now - new Date(league.odds_updated_at).getTime()) / 3.6e6;
  const stale = ageHours > ODDS_STALE_HOURS;
  return (
    <div
      role={stale ? 'status' : undefined}
      className={`flex items-start gap-2.5 rounded-2xl border px-4 py-3 text-xs sm:text-sm ${
        stale ? 'bg-amber-50 border-amber-200 text-amber-900' : 'bg-white border-slate-200 text-slate-600'
      }`}
    >
      {stale ? (
        <AlertTriangle className="w-4 h-4 mt-px shrink-0 text-amber-600" aria-hidden="true" />
      ) : (
        <Clock className="w-4 h-4 mt-px shrink-0 text-slate-400" aria-hidden="true" />
      )}
      <p>
        <span className="font-bold">Odds as of {formatTipoff(league.odds_updated_at)}</span> ({timeAgo(league.odds_updated_at, now)}).{' '}
        {stale
          ? 'Lines have probably moved since, so check the current price with the sportsbook before betting. '
          : ''}
        Odds refresh once a day, around 8:45am ET (7:15pm IST).
      </p>
    </div>
  );
}

type GameFilter = 'all' | 'leans' | 'upsets';
type GameSort = 'time' | 'confidence' | 'edge';
type GamesTab = 'upcoming' | 'live' | 'finished' | 'upsets' | 'mismatch';

/** Finished tab: Eastern days loaded at first, and how far back "Show results from…" can go. */
const FINISHED_INITIAL_DAYS = 2;
const FINISHED_MAX_DAYS = 14;

const EMPTY_CARD_CLASS = 'bg-white rounded-3xl p-8 sm:p-10 text-center border border-slate-200 shadow-xs';
const LINK_BUTTON_CLASS = 'text-xs font-bold text-brand-pink hover:text-brand-pink-dark cursor-pointer';

interface AnalysedGame {
  game: CbbGame;
  prediction: GamePrediction | null;
  started: boolean;
  leans: LeanItem[];
}

function GamesView({ league, now }: { league: CbbLeague; now: number }) {
  const [gamesTab, setGamesTab] = useState<GamesTab>('upcoming');
  // Held here so they survive a trip to the Finished tab and back.
  const [filter, setFilter] = useState<GameFilter>('all');
  const [sort, setSort] = useState<GameSort>('time');
  const teamsById = useMemo(() => new Map(league.teams.map((t) => [t.id, t])), [league]);
  const liveScores = useCbbLiveScores(league.games, scoreboardSlug(league.odds_sport_key));
  const liveCount = league.games.filter((g) => liveScores.get(g.id)?.state === 'live').length;

  const tabs: [GamesTab, string][] = [
    ['upcoming', 'Upcoming'],
    ['live', 'Live'],
    ['finished', 'Finished'],
    ['upsets', 'Upsets'],
    ['mismatch', 'Mismatch'],
  ];

  return (
    <div className="flex flex-col gap-4">
      {/* Inset shadow instead of border-b, so the row can scroll on narrow phones without clipping the underline. */}
      <div
        className="flex gap-4 sm:gap-6 overflow-x-auto scrollbar-hide shadow-[inset_0_-1px_0_var(--color-slate-200)]"
        role="group"
        aria-label={`${league.title} games`}
      >
        {tabs.map(([value, label]) => (
          <button
            key={value}
            type="button"
            aria-pressed={gamesTab === value}
            onClick={() => setGamesTab(value)}
            className={`shrink-0 border-b-2 px-1 pt-1 pb-2.5 text-sm font-bold whitespace-nowrap transition-colors cursor-pointer ${
              gamesTab === value ? 'border-brand-pink text-slate-900' : 'border-transparent text-slate-500 hover:text-slate-700'
            }`}
          >
            {label}
            {value === 'live' && liveCount > 0 && (
              <span className="ml-1.5 inline-flex items-center gap-1 rounded-full bg-brand-pink px-1.5 py-0.5 text-[10px] leading-none text-white tabular-nums">
                <span className="w-1.5 h-1.5 rounded-full bg-white animate-pulse" />
                {liveCount}
              </span>
            )}
          </button>
        ))}
      </div>

      {gamesTab === 'upcoming' || gamesTab === 'live' ? (
        <UpcomingGames
          mode={gamesTab}
          league={league}
          now={now}
          teamsById={teamsById}
          liveScores={liveScores}
          filter={filter}
          onFilterChange={setFilter}
          sort={sort}
          onSortChange={setSort}
          onShowTab={setGamesTab}
        />
      ) : gamesTab === 'finished' ? (
        <FinishedGames league={league} now={now} teamsById={teamsById} />
      ) : gamesTab === 'upsets' ? (
        <UpsetGames league={league} now={now} teamsById={teamsById} />
      ) : (
        <MismatchGames league={league} now={now} teamsById={teamsById} />
      )}
    </div>
  );
}

/** Upcoming tab (not started yet) or Live tab (in progress), from the same odds pull. */
function UpcomingGames({
  mode,
  league,
  now,
  teamsById,
  liveScores,
  filter: filterSetting,
  onFilterChange: setFilter,
  sort,
  onSortChange: setSort,
  onShowTab,
}: {
  mode: 'upcoming' | 'live';
  league: CbbLeague;
  now: number;
  teamsById: Map<string, CbbTeam>;
  liveScores: Map<string, CbbLiveScore>;
  filter: GameFilter;
  onFilterChange: (filter: GameFilter) => void;
  sort: GameSort;
  onSortChange: (sort: GameSort) => void;
  onShowTab: (tab: GamesTab) => void;
}) {
  const isLiveTab = mode === 'live';
  // Leans are pre-game only, so the Live tab always shows every game.
  const filter = isLiveTab ? 'all' : filterSetting;

  const analysed = useMemo<AnalysedGame[]>(() => {
    const cutoff = now - HIDE_GAMES_STARTED_HOURS_AGO * 3600 * 1000;
    return league.games
      .filter((g) => new Date(g.commence_time).getTime() > cutoff)
      .map((game) => {
        const prediction = predictGame(game, teamsById, modelSettingsFor(league.odds_sport_key));
        const started = new Date(game.commence_time).getTime() <= now;
        return { game, prediction, started, leans: prediction && !started ? describeLeans(game, prediction) : [] };
      });
  }, [league, now, teamsById]);

  // Every other Division I game ESPN lists (sportsbooks skip many, e.g. vs non-D-I opponents).
  const espnDays = useMemo(() => upcomingEspnDays(UPCOMING_ESPN_DAYS, now), [now]);
  const scoreboard = useCbbFinishedGames(scoreboardSlug(league.odds_sport_key), espnDays);
  const noLines = useMemo(() => {
    const open = scoreboard.flatMap((d) => d.games).filter((g) => g.state === 'pre' || g.state === 'live');
    const onBoard = new Set(league.games.map((g) => findEspnGame(g, open)?.id));
    return open
      .filter((g) => !onBoard.has(g.id) && g.state === (isLiveTab ? 'live' : 'pre'))
      .sort((a, b) => Date.parse(a.startsAt) - Date.parse(b.startsAt));
  }, [scoreboard, league, isLiveTab]);
  const noLinesSection = (
    <NoLinesGames games={noLines} teamsById={teamsById} note={noLinesNote(league.odds_sport_key)} />
  );

  const showTabButton = (tab: GamesTab, label: string) => (
    <button type="button" onClick={() => onShowTab(tab)} className={`mt-3 ${LINK_BUTTON_CLASS}`}>
      {label} →
    </button>
  );
  const showFinishedButton = showTabButton('finished', 'See finished games');

  if (league.odds_status === 'inactive') {
    return (
      <div className="flex flex-col gap-5">
        <div className={EMPTY_CARD_CLASS}>
          <p className="text-slate-700 font-semibold">No {league.title} betting lines are posted right now.</p>
          <p className="text-slate-500 text-sm mt-1">
            {league.odds_sport_key.startsWith('tennis')
              ? 'The Odds API only has tennis odds while a Grand Slam, Masters or bigger 500 event is being played; they appear here once the next one starts. Rankings are still current — see the Rankings tab.'
              : 'The Odds API has no active games for this league. Team records are still current — see the Team Records tab.'}
          </p>
          {showFinishedButton}
        </div>
        {noLinesSection}
      </div>
    );
  }

  // Games ESPN has marked final move to the Finished tab; started ones (or ESPN says live) to the Live tab.
  const notFinal = analysed.filter((a) => liveScores.get(a.game.id)?.state !== 'final');
  const finishedCount = analysed.length - notFinal.length;
  const inPlay = (a: AnalysedGame) => {
    const state = liveScores.get(a.game.id)?.state;
    return state === 'live' || (a.started && state === undefined);
  };
  const upcoming = notFinal.filter((a) => inPlay(a) === isLiveTab);
  const otherCount = notFinal.length - upcoming.length;

  if (upcoming.length === 0) {
    return (
      <div className="flex flex-col gap-5">
        <div className={EMPTY_CARD_CLASS}>
          <p className="text-slate-700 font-semibold">
            {isLiveTab
              ? `No ${league.title} games are live right now.`
              : finishedCount > 0 && otherCount === 0
                ? 'Every game in the latest odds pull has finished.'
                : 'No upcoming games in the latest odds pull.'}
          </p>
          <p className="text-slate-500 text-sm mt-1">
            {isLiveTab
              ? 'Games move here once they start, with live scores from ESPN.'
              : `Odds last pulled ${timeAgo(league.odds_updated_at, now)}.`}
          </p>
          {otherCount > 0
            ? showTabButton(isLiveTab ? 'upcoming' : 'live', isLiveTab ? 'See upcoming games' : 'See live games')
            : showFinishedButton}
        </div>
        {noLinesSection}
      </div>
    );
  }

  const counts: Record<GameFilter, number> = {
    all: upcoming.length,
    leans: upcoming.filter((a) => a.leans.length > 0).length,
    upsets: upcoming.filter((a) => a.prediction?.recordsDisagree).length,
  };
  const strongestLean = (a: AnalysedGame) => Math.max(-1, ...a.leans.map((l) => l.strength));
  const isLive = (a: AnalysedGame) => (liveScores.get(a.game.id)?.state === 'live' ? 1 : 0);
  const isLiveUpset = (a: AnalysedGame) => (findUpset(a.prediction, liveScores.get(a.game.id))?.kind === 'live' ? 1 : 0);
  const visible = upcoming
    .filter((a) => (filter === 'leans' ? a.leans.length > 0 : filter === 'upsets' ? a.prediction?.recordsDisagree : true))
    .sort(
      (a, b) =>
        // Live upsets first, then other games in progress, whatever the sort.
        isLiveUpset(b) - isLiveUpset(a) ||
        isLive(b) - isLive(a) ||
        (sort === 'confidence'
          ? (b.prediction?.pickProb ?? 0) - (a.prediction?.pickProb ?? 0)
          : sort === 'edge'
            ? strongestLean(b) - strongestLean(a)
            : a.game.commence_time.localeCompare(b.game.commence_time))
    );

  const filterLabels: Record<GameFilter, string> = { all: 'All games', leans: 'With a lean', upsets: 'Upset watch' };

  return (
    <div className="flex flex-col gap-4">
      <OddsFreshness league={league} now={now} />

      {!isLiveTab && (
        <TopLeans
          entries={upcoming.flatMap((a) => a.leans.map((lean) => ({ game: a.game, lean })))}
          upcomingCount={upcoming.filter((a) => !a.started).length}
        />
      )}

      {/* Filters + sort */}
      <div className={`${isLiveTab ? 'hidden' : 'flex'} flex-col sm:flex-row sm:items-center justify-between gap-2.5`}>
        <div className="flex gap-2 overflow-x-auto scrollbar-hide -mx-4 px-4 sm:mx-0 sm:px-0" role="group" aria-label="Filter games">
          {(Object.keys(filterLabels) as GameFilter[]).map((f) => (
            <button
              key={f}
              type="button"
              aria-pressed={filter === f}
              onClick={() => setFilter(f)}
              className={`shrink-0 px-3.5 py-2 rounded-full text-xs font-bold border transition-colors cursor-pointer ${
                filter === f
                  ? 'bg-slate-900 text-white border-transparent'
                  : 'bg-white text-slate-600 border-slate-200 hover:bg-slate-50'
              }`}
            >
              {filterLabels[f]} <span className="opacity-60 tabular-nums">{counts[f]}</span>
            </button>
          ))}
        </div>
        <label className="flex items-center gap-2 text-xs sm:text-sm text-slate-600 font-medium shrink-0">
          Sort
          <select
            value={sort}
            onChange={(e) => setSort(e.target.value as GameSort)}
            className="bg-white border border-slate-200 hover:border-slate-300 rounded-lg px-2.5 py-1.5 sm:py-1 font-semibold focus:outline-none focus:border-[#FA2E72] cursor-pointer text-base sm:text-sm"
          >
            <option value="time">Tip-off time</option>
            <option value="confidence">Most confident pick</option>
            <option value="edge">Biggest edge</option>
          </select>
        </label>
      </div>

      {finishedCount > 0 && (
        <button type="button" onClick={() => onShowTab('finished')} className={`self-start -mt-1 ${LINK_BUTTON_CLASS}`}>
          {finishedCount} finished {finishedCount === 1 ? 'game' : 'games'} moved to the Finished tab →
        </button>
      )}

      {visible.length === 0 ? (
        <div className="bg-white rounded-3xl p-8 text-center border border-slate-200 shadow-xs text-sm text-slate-500">
          No games match this filter right now.
        </div>
      ) : (
        <div className="flex flex-col gap-3">
          {visible.map((a) => (
            <GameCard
              key={a.game.id}
              game={a.game}
              prediction={a.prediction}
              started={a.started}
              live={liveScores.get(a.game.id)}
            />
          ))}
        </div>
      )}

      {filter === 'all' && noLinesSection}
    </div>
  );
}

function noLinesNote(oddsSportKey: string): string {
  if (oddsSportKey.includes('ncaab')) {
    return 'Other Division I games from ESPN. Sportsbooks often skip games against non-Division I teams, and lines can appear closer to tip-off.';
  }
  if (oddsSportKey.startsWith('tennis')) {
    return 'Other singles matches from ESPN. The Odds API only covers the bigger tournaments, and lines can appear closer to the match.';
  }
  return 'Games on ESPN’s schedule that weren’t in the latest odds pull. Lines usually appear closer to the game.';
}

/** ESPN Division I games (upcoming or live) that aren't on the odds board. */
function NoLinesGames({
  games,
  teamsById,
  note,
}: {
  games: EspnCbbGame[];
  teamsById: Map<string, CbbTeam>;
  note: string;
}) {
  if (games.length === 0) return null;
  return (
    <section aria-labelledby="no-lines-games" className="flex flex-col gap-2.5">
      <div>
        <h3 id="no-lines-games" className="text-sm font-extrabold text-slate-900">
          More games without betting lines <span className="text-slate-400 tabular-nums">{games.length}</span>
        </h3>
        <p className="text-xs text-slate-500 font-medium">
          {note}
        </p>
      </div>
      <div className="grid grid-cols-1 md:grid-cols-2 gap-2.5">
        {games.map((g) => (
          <ResultCard key={g.id} game={g} teamsById={teamsById} />
        ))}
      </div>
    </section>
  );
}

interface FinishedBoardGame {
  game: CbbGame;
  live: CbbLiveScore;
  prediction: GamePrediction | null;
}

/**
 * Finished games from ESPN's Division I scoreboard, by US Eastern game date.
 * The odds snapshot only lists games that hadn't started at the daily pull, so
 * ESPN is the only source for results. Games from the odds board are shown as
 * full cards with their pre-game lines greyed out; the rest as score cards.
 */
function FinishedGames({ league, now, teamsById }: { league: CbbLeague; now: number; teamsById: Map<string, CbbTeam> }) {
  const [dayCount, setDayCount] = useState(FINISHED_INITIAL_DAYS);
  const [query, setQuery] = useState('');
  const days = useMemo(() => recentEspnDays(FINISHED_MAX_DAYS, now), [now]);
  const scoreboard = useCbbFinishedGames(scoreboardSlug(league.odds_sport_key), days.slice(0, dayCount));

  const sections = useMemo(
    () =>
      scoreboard.map(({ day, status, games }) => {
        const finals = games.filter((g) => g.state === 'final');
        const onBoard = new Set<string>();
        const board: FinishedBoardGame[] = [];
        for (const game of league.games) {
          const espn = findEspnGame(game, finals);
          const live = espn && findScore(game, [espn]);
          if (!espn || !live) continue;
          onBoard.add(espn.id);
          board.push({ game, live, prediction: predictGame(game, teamsById, modelSettingsFor(league.odds_sport_key)) });
        }
        const latestFirst = (a: string, b: string) => Date.parse(b) - Date.parse(a);
        board.sort((a, b) => latestFirst(a.game.commence_time, b.game.commence_time));
        const others = finals.filter((g) => !onBoard.has(g.id)).sort((a, b) => latestFirst(a.startsAt, b.startsAt));
        return { day, status, board, others };
      }),
    [scoreboard, league, teamsById]
  );

  const q = query.trim().toLowerCase();
  const matches = (...names: (string | null | undefined)[]) => !q || names.some((n) => n?.toLowerCase().includes(q));

  return (
    <div className="flex flex-col gap-5">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2.5">
        <p className="text-xs text-slate-500 font-medium">
          Final scores from ESPN, grouped by US game date (Eastern time). Games from the odds board keep their pre-game
          lines, greyed out.
        </p>
        <label className="flex items-center gap-2 bg-white border border-slate-200 rounded-full px-4 py-2.5 sm:py-2 shadow-xs sm:w-64 shrink-0 focus-within:border-brand-pink/50 focus-within:ring-2 focus-within:ring-brand-pink/15">
          <Search className="w-4 h-4 text-slate-400" aria-hidden="true" />
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search team"
            aria-label="Search finished games by team"
            enterKeyHint="search"
            className="flex-1 bg-transparent text-base sm:text-sm outline-none placeholder:text-slate-400 min-w-0"
          />
        </label>
      </div>

      {sections.map(({ day, status, board, others }) => {
        const shownBoard = board.filter(({ game }) =>
          matches(game.home.name, game.home.short_name, game.away.name, game.away.short_name)
        );
        const shownOthers = others.filter((g) =>
          matches(
            g.homeTeam.name,
            g.homeTeam.shortName,
            g.awayTeam.name,
            g.awayTeam.shortName,
            teamsById.get(g.homeId)?.name,
            teamsById.get(g.awayId)?.name
          )
        );
        const total = board.length + others.length;
        const shown = shownBoard.length + shownOthers.length;

        return (
          <section key={day} aria-labelledby={`finished-${day}`} className="flex flex-col gap-3">
            <div className="flex items-baseline justify-between gap-3 border-b border-slate-100 pb-1.5">
              <h2 id={`finished-${day}`} className="text-sm font-extrabold text-slate-900">
                {formatEspnDay(day)}
              </h2>
              {status === 'ok' && total > 0 && (
                <span className="text-xs font-semibold text-slate-400 tabular-nums">
                  {q ? `${shown} of ${total}` : total} finished
                </span>
              )}
            </div>

            {status === 'loading' ? (
              <p className="flex items-center gap-2 py-3 text-sm font-medium text-slate-500">
                <Loader2 className="w-4 h-4 animate-spin text-brand-pink" aria-hidden="true" />
                Loading results…
              </p>
            ) : status === 'error' ? (
              <p className="py-3 text-sm font-medium text-rose-700">
                Couldn&apos;t load results from ESPN. Retrying every minute.
              </p>
            ) : shown === 0 ? (
              <p className="py-3 text-sm text-slate-500">
                {total === 0 ? 'No finished games yet.' : 'No teams match your search.'}
              </p>
            ) : (
              <>
                {shownBoard.length > 0 && (
                  <div className="flex flex-col gap-3">
                    <h3 className="text-[10px] uppercase tracking-wider font-bold text-slate-400">On the odds board</h3>
                    {shownBoard.map((b) => (
                      <GameCard key={b.game.id} game={b.game} prediction={b.prediction} started live={b.live} />
                    ))}
                  </div>
                )}
                {shownOthers.length > 0 && (
                  <div className="flex flex-col gap-2.5">
                    {shownBoard.length > 0 && (
                      <h3 className="text-[10px] uppercase tracking-wider font-bold text-slate-400">
                        Other Division I results
                      </h3>
                    )}
                    <div className="grid grid-cols-1 md:grid-cols-2 gap-2.5">
                      {shownOthers.map((g) => (
                        <ResultCard key={g.id} game={g} teamsById={teamsById} />
                      ))}
                    </div>
                  </div>
                )}
              </>
            )}
          </section>
        );
      })}

      {dayCount < FINISHED_MAX_DAYS && (
        <button
          type="button"
          onClick={() => setDayCount((c) => c + 1)}
          className="self-center px-5 py-2 rounded-full border border-slate-200 bg-white text-xs font-bold text-slate-700 hover:bg-slate-50 cursor-pointer active:scale-95"
        >
          Show results from {formatEspnDay(days[dayCount])}
        </button>
      )}
    </div>
  );
}

/**
 * Odds-board games where the betting favorite is trailing (live) or lost (final),
 * from ESPN's scoreboard for the last FINISHED_INITIAL_DAYS Eastern days.
 */
function UpsetGames({ league, now, teamsById }: { league: CbbLeague; now: number; teamsById: Map<string, CbbTeam> }) {
  const days = useMemo(() => recentEspnDays(FINISHED_INITIAL_DAYS, now), [now]);
  // Time of the last manual refresh; it is still running while any day was fetched before it.
  const [refreshedAt, setRefreshedAt] = useState(0);
  const scoreboard = useCbbFinishedGames(scoreboardSlug(league.odds_sport_key), days, refreshedAt);
  const refreshing = refreshedAt > 0 && scoreboard.some((d) => (d.fetchedAt ?? 0) < refreshedAt);
  const fetchTimes = scoreboard.map((d) => d.fetchedAt).filter((t): t is number => t !== null);
  const updatedAt = fetchTimes.length === scoreboard.length && fetchTimes.length > 0 ? Math.min(...fetchTimes) : null;

  const upsets = useMemo(() => {
    const espnGames = scoreboard.flatMap((d) => d.games);
    return league.games
      .flatMap((game) => {
        const live = findScore(game, espnGames) ?? undefined;
        const prediction = predictGame(game, teamsById, modelSettingsFor(league.odds_sport_key));
        const upset = findUpset(prediction, live);
        return upset && live ? [{ game, prediction, live, upset }] : [];
      })
      .sort((a, b) => Date.parse(b.game.commence_time) - Date.parse(a.game.commence_time));
  }, [scoreboard, league, teamsById]);

  const sections: [Upset['kind'], string][] = [
    ['live', 'Happening now'],
    ['final', 'Final'],
  ];
  const loading = scoreboard.some((d) => d.status === 'loading');

  return (
    <div className="flex flex-col gap-5">
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2.5">
        <p className="text-xs text-slate-500 font-medium">
          Games where the betting favorite is trailing or lost, from the last {FINISHED_INITIAL_DAYS} days. Live scores
          refresh every minute.
        </p>
        <div className="flex items-center gap-3 shrink-0">
          {updatedAt !== null && (
            <span className="text-[11px] font-semibold text-slate-400 tabular-nums">
              Updated {new Date(updatedAt).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit', second: '2-digit' })}
            </span>
          )}
          <button
            type="button"
            onClick={() => setRefreshedAt(Date.now())}
            disabled={refreshing}
            className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-full border border-slate-200 bg-white text-xs font-bold text-slate-700 hover:bg-slate-50 disabled:opacity-60 disabled:cursor-not-allowed cursor-pointer active:scale-95 transition-colors"
          >
            <RefreshCw className={`w-3.5 h-3.5 ${refreshing ? 'animate-spin' : ''}`} aria-hidden="true" />
            {refreshing ? 'Refreshing…' : 'Refresh'}
          </button>
        </div>
      </div>
      {upsets.length === 0 ? (
        <div className={EMPTY_CARD_CLASS}>
          {loading ? (
            <p className="flex items-center justify-center gap-2 text-sm font-medium text-slate-500">
              <Loader2 className="w-4 h-4 animate-spin text-brand-pink" aria-hidden="true" />
              Loading scores…
            </p>
          ) : (
            <p className="text-slate-700 font-semibold">No upsets right now. Every favorite is leading or won.</p>
          )}
        </div>
      ) : (
        sections.map(([kind, title]) => {
          const shown = upsets.filter((u) => u.upset.kind === kind);
          return (
            shown.length > 0 && (
              <section key={kind} aria-label={title} className="flex flex-col gap-3">
                <h2 className="text-sm font-extrabold text-slate-900 border-b border-slate-100 pb-1.5">
                  {title} <span className="text-slate-400 tabular-nums">{shown.length}</span>
                </h2>
                {shown.map((u) => (
                  <GameCard key={u.game.id} game={u.game} prediction={u.prediction} started live={u.live} />
                ))}
              </section>
            )
          );
        })
      )}
    </div>
  );
}

/**
 * Odds-board games where the team with the better win–loss record is the moneyline
 * underdog (the card's MISMATCH badge), grouped by live / upcoming / final.
 */
function MismatchGames({ league, now, teamsById }: { league: CbbLeague; now: number; teamsById: Map<string, CbbTeam> }) {
  const liveScores = useCbbLiveScores(league.games, scoreboardSlug(league.odds_sport_key));

  const groups = useMemo(() => {
    const cutoff = now - HIDE_GAMES_STARTED_HOURS_AGO * 3600 * 1000;
    const result = { live: [] as MismatchEntry[], upcoming: [] as MismatchEntry[], final: [] as MismatchEntry[] };
    for (const game of [...league.games].sort((a, b) => a.commence_time.localeCompare(b.commence_time))) {
      const mismatch = findRecordOddsMismatch(game);
      if (!mismatch) continue;
      const live = liveScores.get(game.id);
      const tipoff = Date.parse(game.commence_time);
      const entry = { game, mismatch, live, prediction: predictGame(game, teamsById, modelSettingsFor(league.odds_sport_key)), started: tipoff <= now };
      if (live?.state === 'final') result.final.push(entry);
      else if (live?.state === 'live') result.live.push(entry);
      else if (tipoff > cutoff && live?.state !== 'off') result.upcoming.push(entry);
    }
    result.final.reverse();
    return result;
  }, [league, liveScores, now, teamsById]);

  const betterRecordWins = groups.final.filter((e) => e.live?.winner === e.mismatch.side).length;
  const sections: [keyof typeof groups, string][] = [
    ['live', 'Happening now'],
    ['upcoming', 'Upcoming'],
    ['final', 'Final'],
  ];
  const total = groups.live.length + groups.upcoming.length + groups.final.length;

  return (
    <div className="flex flex-col gap-5">
      <p className="text-xs text-slate-500 font-medium">
        Games where the team with the better win–loss record is the betting underdog, from the latest odds pull. Live
        scores from ESPN.
      </p>
      {total === 0 ? (
        <div className={EMPTY_CARD_CLASS}>
          <p className="text-slate-700 font-semibold">No mismatches in the latest odds pull.</p>
          <p className="text-slate-500 text-sm mt-1">Every favorite also has the better record.</p>
        </div>
      ) : (
        sections.map(([key, title]) => {
          const shown = groups[key];
          return (
            shown.length > 0 && (
              <section key={key} aria-label={title} className="flex flex-col gap-3">
                <h2 className="text-sm font-extrabold text-slate-900 border-b border-slate-100 pb-1.5">
                  {title} <span className="text-slate-400 tabular-nums">{shown.length}</span>
                  {key === 'final' && (
                    <span className="ml-2 text-xs font-semibold text-slate-500">
                      Better record won {betterRecordWins} of {shown.length}
                    </span>
                  )}
                </h2>
                {shown.map((e) => (
                  <GameCard key={e.game.id} game={e.game} prediction={e.prediction} started={e.started} live={e.live} />
                ))}
              </section>
            )
          );
        })
      )}
    </div>
  );
}

interface MismatchEntry {
  game: CbbGame;
  mismatch: RecordOddsMismatch;
  live: CbbLiveScore | undefined;
  prediction: GamePrediction | null;
  started: boolean;
}

/** Tennis "Rankings" tab: ESPN's top-150 singles ranking, searchable. */
function RankingsView({ league }: { league: CbbLeague }) {
  const [query, setQuery] = useState('');
  const q = query.trim().toLowerCase();
  const shown = league.teams.filter(
    (p) => !q || p.name.toLowerCase().includes(q) || (p.conference ?? '').toLowerCase().includes(q)
  );
  return (
    <div className="flex flex-col gap-3">
      <label className="flex items-center gap-2 bg-white border border-slate-200 rounded-full px-4 py-2.5 sm:py-2 shadow-xs sm:w-72 focus-within:border-brand-pink/50 focus-within:ring-2 focus-within:ring-brand-pink/15">
        <Search className="w-4 h-4 text-slate-400" aria-hidden="true" />
        <input
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="Search player or country"
          aria-label="Search rankings"
          className="flex-1 bg-transparent text-base sm:text-sm outline-none placeholder:text-slate-400 min-w-0"
        />
      </label>
      <div className="bg-white rounded-2xl border border-slate-200 shadow-xs overflow-hidden">
        <table className="w-full text-sm">
          <thead className="bg-slate-50 text-[11px] uppercase tracking-wider text-slate-500">
            <tr>
              <th className="px-3 py-2.5 text-left w-14">Rank</th>
              <th className="px-3 py-2.5 text-left">Player</th>
              <th className="px-3 py-2.5 text-left hidden sm:table-cell">Country</th>
              <th className="px-3 py-2.5 text-right">Points</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-slate-100">
            {shown.map((p) => (
              <tr key={p.id}>
                <td className="px-3 py-2.5 font-bold text-slate-500 tabular-nums">{p.rank ?? '—'}</td>
                <td className="px-3 py-2.5">
                  <span className="flex items-center gap-2.5 min-w-0">
                    <TeamLogo src={p.logo} name={p.name} size={24} />
                    <span className="font-bold text-slate-900 truncate">{p.name}</span>
                  </span>
                </td>
                <td className="px-3 py-2.5 text-slate-600 hidden sm:table-cell">{p.conference ?? '—'}</td>
                <td className="px-3 py-2.5 text-right font-semibold tabular-nums">{p.points?.toLocaleString() ?? '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {shown.length === 0 && <p className="p-6 text-center text-sm text-slate-500">No players match “{query}”.</p>}
      </div>
    </div>
  );
}

function StandingsView({ league }: { league: CbbLeague }) {
  const [query, setQuery] = useState('');
  const [conference, setConference] = useState('All');
  const [limit, setLimit] = useState(STANDINGS_PAGE_SIZE);

  const conferences = useMemo(
    () => ['All', ...Array.from(new Set(league.teams.map((t) => t.conference).filter(Boolean))).sort()],
    [league]
  );

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return league.teams.filter(
      (t: CbbTeam) =>
        (conference === 'All' || t.conference === conference) &&
        (!q ||
          t.name.toLowerCase().includes(q) ||
          (t.abbreviation || '').toLowerCase() === q ||
          (t.conference || '').toLowerCase().includes(q))
    );
  }, [league, query, conference]);

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-col sm:flex-row gap-2 sm:gap-3">
        <label className="flex-1 flex items-center gap-2 bg-white border border-slate-200 rounded-full px-4 py-2.5 sm:py-2 shadow-xs focus-within:border-[#FA2E72]/50 focus-within:ring-2 focus-within:ring-[#FA2E72]/15">
          <Search className="w-4 h-4 text-slate-400" />
          <input
            value={query}
            onChange={(e) => {
              setQuery(e.target.value);
              setLimit(STANDINGS_PAGE_SIZE);
            }}
            placeholder="Search team or conference"
            enterKeyHint="search"
            className="flex-1 bg-transparent text-base sm:text-sm outline-none placeholder:text-slate-400 min-w-0"
          />
        </label>
        <select
          value={conference}
          onChange={(e) => {
            setConference(e.target.value);
            setLimit(STANDINGS_PAGE_SIZE);
          }}
          className="bg-white border border-slate-200 rounded-full px-4 py-2.5 sm:py-2 text-base sm:text-sm font-semibold text-slate-700 shadow-xs cursor-pointer"
        >
          {conferences.map((c) => (
            <option key={c} value={c}>
              {c === 'All' ? 'All conferences' : c}
            </option>
          ))}
        </select>
      </div>

      <div className="bg-white border border-slate-100 rounded-3xl shadow-xs overflow-hidden">
        <div className="overflow-x-auto">
          <table className="w-full text-sm min-w-[680px] sm:min-w-[720px]">
            <thead className="bg-slate-50/80">
              <tr className="text-[10px] uppercase tracking-wider text-slate-400 text-left">
                <th className="py-3 pl-4 pr-2 font-bold w-12 min-w-12 sticky left-0 z-10 bg-slate-50">#</th>
                <th className="py-3 px-2 font-bold sticky left-12 z-10 bg-slate-50">Team</th>
                <th className="py-3 px-2 font-bold text-center">W-L</th>
                <th className="py-3 px-2 font-bold text-center">Home</th>
                <th className="py-3 px-2 font-bold text-center">Away</th>
                <th className="py-3 px-2 font-bold text-center">Conf</th>
                <th className="py-3 px-2 font-bold text-center">Streak</th>
                <th className="py-3 px-2 font-bold text-center">PPG</th>
                <th className="py-3 pl-2 pr-4 font-bold text-center">Opp PPG</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100">
              {filtered.slice(0, limit).map((t, i) => (
                <tr key={t.id} className="group text-slate-700 hover:bg-slate-50/60">
                  <td className="py-2.5 pl-4 pr-2 w-12 min-w-12 text-xs font-bold text-slate-400 sticky left-0 z-10 bg-white group-hover:bg-slate-50">
                    {i + 1}
                  </td>
                  <td className="py-2.5 px-2 sticky left-12 z-10 bg-white group-hover:bg-slate-50 shadow-[6px_0_6px_-6px_rgba(15,23,42,0.12)] sm:shadow-none">
                    <div className="flex items-center gap-2.5 min-w-0 w-[9.5rem] sm:w-auto">
                      <TeamLogo src={t.logo} name={t.short_name || t.name} size={28} />
                      <div className="min-w-0">
                        <div className="font-bold text-slate-900 truncate">{t.name}</div>
                        <div className="text-[11px] text-slate-400 font-medium truncate">{t.conference}</div>
                      </div>
                    </div>
                  </td>
                  <td className="py-2.5 px-2 text-center font-extrabold text-slate-900">{t.record ?? `${t.wins}-${t.losses}`}</td>
                  <td className="py-2.5 px-2 text-center">{t.home_record ?? '—'}</td>
                  <td className="py-2.5 px-2 text-center">{t.away_record ?? '—'}</td>
                  <td className="py-2.5 px-2 text-center">{t.conference_record ?? '—'}</td>
                  <td className="py-2.5 px-2 text-center">
                    <StreakBadge streak={t.streak} />
                  </td>
                  <td className="py-2.5 px-2 text-center">{t.ppg ?? '—'}</td>
                  <td className="py-2.5 pl-2 pr-4 text-center">{t.opp_ppg ?? '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {filtered.length === 0 && <p className="p-8 text-center text-slate-500 text-sm">No teams match your search.</p>}
      </div>

      {filtered.length > limit && (
        <button
          onClick={() => setLimit((l) => l + STANDINGS_PAGE_SIZE)}
          className="self-center px-5 py-2 rounded-full border border-slate-200 bg-white text-xs font-bold text-slate-700 hover:bg-slate-50 cursor-pointer active:scale-95"
        >
          Show more ({filtered.length - limit} left)
        </button>
      )}
    </div>
  );
}

// The admin password is remembered for this browser tab only, so it isn't asked on every press.
const ADMIN_KEY_STORAGE = 'cbb-admin-key';

function readAdminKey(): string {
  try {
    return sessionStorage.getItem(ADMIN_KEY_STORAGE) ?? '';
  } catch {
    return '';
  }
}

function writeAdminKey(key: string | null) {
  try {
    if (key) sessionStorage.setItem(ADMIN_KEY_STORAGE, key);
    else sessionStorage.removeItem(ADMIN_KEY_STORAGE);
  } catch {
    // Storage blocked: the password is simply asked again next time.
  }
}

const SPORT_CONFIG: Record<OddsSport, { title: string; dataLabel: string }> = {
  'college-basketball': { title: 'College Basketball Odds', dataLabel: 'college basketball' },
  nba: { title: 'NBA Odds', dataLabel: 'NBA' },
  nfl: { title: 'NFL Odds', dataLabel: 'NFL' },
  tennis: { title: 'Tennis Odds', dataLabel: 'tennis' },
};

/** The odds page for one sport: College Basketball (men + women), NBA or NFL. */
export function OddsBoard({ sport }: { sport: OddsSport }) {
  const config = SPORT_CONFIG[sport];
  const isCollege = sport === 'college-basketball';
  const players = sport === 'tennis';
  const { gender, setGender } = useSports();
  // College: Men / Women. Tennis: ATP / WTA (stored as the same Men / Women choice).
  const leagueToggle: [GenderType, string][] | null = isCollege
    ? [['Men', 'Men'], ['Women', 'Women']]
    : players
      ? [['Men', 'ATP'], ['Women', 'WTA']]
      : null;
  const [data, setData] = useState<CollegeBasketballData | null>(null);
  const [loading, setLoading] = useState(true);
  const [tab, setTab] = useState<'games' | 'teams' | 'alerts'>('games');
  // Captured once on load so renders stay pure; drives 'started' badges and 'updated X ago'.
  const [now, setNow] = useState(0);
  const [refreshing, setRefreshing] = useState(false);
  const [refreshNotice, setRefreshNotice] = useState<{ ok: boolean; text: string } | null>(null);
  const [kalshi, setKalshi] = useState<KalshiPrices | null>(null);

  const handleFetchOdds = async () => {
    const key = readAdminKey() || window.prompt('Admin password (each fetch uses Odds API credits):')?.trim();
    if (!key) return;
    setRefreshing(true);
    setRefreshNotice(null);
    try {
      const fresh = await refreshOdds(sport, key);
      writeAdminKey(key);
      setData(fresh);
      setNow(Date.now());
      const left = fresh.odds_api_credits?.remaining;
      setRefreshNotice({ ok: true, text: left != null ? `Odds updated · ${left} credits left this month` : 'Odds updated' });
    } catch (err) {
      if (err instanceof AdminAuthError) writeAdminKey(null);
      setRefreshNotice({ ok: false, text: err instanceof Error ? err.message : 'Could not fetch odds' });
    } finally {
      setRefreshing(false);
    }
  };

  useEffect(() => {
    let cancelled = false;
    (sport === 'college-basketball' ? getCollegeBasketball() : getProOdds(sport))
      .then((d) => {
        if (cancelled) return;
        setData(d);
        setNow(Date.now());
      })
      .finally(() => !cancelled && setLoading(false));
    return () => {
      cancelled = true;
    };
  }, [sport]);

  // Kalshi prices are free and live, so poll them while the page is visible.
  useEffect(() => {
    let cancelled = false;
    const load = () => {
      if (document.visibilityState !== 'visible') return;
      getKalshiPrices(sport).then((k) => !cancelled && k && setKalshi(k));
    };
    load();
    const timer = window.setInterval(load, KALSHI_POLL_MS);
    return () => {
      cancelled = true;
      window.clearInterval(timer);
    };
  }, [sport]);

  const leagueKey = isCollege ? (gender === 'Women' ? 'women' : 'men') : players ? (gender === 'Women' ? 'wta' : 'atp') : sport;

  const league =
    sport === 'college-basketball'
      ? gender === 'Women'
        ? data?.leagues.women
        : data?.leagues.men
      : sport === 'tennis'
        ? gender === 'Women'
          ? data?.leagues.wta
          : data?.leagues.atp
        : data?.leagues[sport];

  return (
    <div className="flex flex-col gap-5 sm:gap-6 w-full max-w-6xl mx-auto pb-12">
      <h1 className="sr-only">{config.title}</h1>

      {/* Tabs + Men / Women + Fetch latest odds */}
      <div className="flex flex-col gap-2">
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-2.5 sm:gap-3">
          <div className="flex bg-white rounded-full p-1 border border-slate-200 shadow-xs">
            {(
              [
                ['games', 'Games & Odds'],
                ['teams', players ? 'Rankings' : 'Team Records'],
              ] as const
            ).map(([value, label]) => (
              <button
                key={value}
                type="button"
                aria-pressed={tab === value}
                onClick={() => setTab(value)}
                className={`flex-1 md:flex-none px-2.5 sm:px-6 py-2 rounded-full text-xs font-bold whitespace-nowrap transition-all cursor-pointer ${
                  tab === value ? 'bg-slate-900 text-white shadow-sm' : 'text-slate-600 hover:bg-slate-50'
                }`}
              >
                {label}
              </button>
            ))}
          </div>

          <div className="flex flex-wrap items-center justify-between md:justify-end gap-2.5">
            {leagueToggle && (
              <div className="flex bg-white rounded-full p-1 border border-slate-200 shadow-xs">
                {leagueToggle.map(([g, label]) => (
                  <button
                    key={g}
                    type="button"
                    aria-pressed={gender === g}
                    onClick={() => setGender(g)}
                    className={`flex-1 sm:flex-none px-4 sm:px-6 py-2 rounded-full text-xs font-bold transition-all cursor-pointer ${
                      gender === g ? 'bg-[#E02263] text-white shadow-sm' : 'text-slate-600 hover:bg-slate-50'
                    }`}
                  >
                    {label}
                  </button>
                ))}
              </div>
            )}

            <button
              type="button"
              onClick={handleFetchOdds}
              disabled={refreshing}
              className="inline-flex items-center gap-2 rounded-full bg-white border border-pink-200 px-4 py-2.5 text-xs font-bold text-brand-pink-dark shadow-xs hover:bg-pink-50/60 transition-all cursor-pointer disabled:opacity-60 disabled:cursor-wait active:scale-95 shrink-0"
            >
              <RefreshCw className={`w-3.5 h-3.5 ${refreshing ? 'animate-spin' : ''}`} />
              {refreshing ? 'Fetching odds…' : 'Fetch latest odds'}
            </button>
          </div>
        </div>

        {refreshNotice && (
          <p
            role="status"
            className={`text-xs font-semibold md:text-right ${refreshNotice.ok ? 'text-emerald-700' : 'text-rose-700'}`}
          >
            {refreshNotice.text}
          </p>
        )}
      </div>

      {loading ? (
        <div className="flex flex-col items-center justify-center py-20 gap-3">
          <Loader2 className="w-10 h-10 text-[#FA2E72] animate-spin" />
          <span className="text-sm font-semibold text-slate-500">Loading {config.dataLabel} data...</span>
        </div>
      ) : !league ? (
        <div className="bg-white rounded-3xl p-10 text-center border border-slate-200 shadow-xs">
          <p className="text-slate-700 font-semibold">No {config.dataLabel} data yet.</p>
          <p className="text-slate-500 text-sm mt-1">
            {isCollege ? (
              <>
                Run <code className="font-mono text-xs bg-slate-100 px-1.5 py-0.5 rounded">python3 scraper/college_basketball_odds.py</code>{' '}
                to pull odds and records.
              </>
            ) : (
              'Odds and records arrive with the next daily pull (around 8:45am ET).'
            )}
          </p>
        </div>
      ) : (
        <>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-slate-500 font-medium -mt-1">
            <span className="font-bold text-slate-700">
              {league.title} · {league.season}
            </span>
            {tab !== 'games' && <span>Odds updated {timeAgo(league.odds_updated_at, now)}</span>}
            <span>
              {players ? 'Rankings' : 'Records'} updated {timeAgo(league.records_updated_at, now)}
            </span>
          </div>

          {tab === 'games' ? (
            <PlayersContext.Provider value={players}>
              <KalshiContext.Provider value={kalshi?.leagues[leagueKey]}>
                <GamesView league={league} now={now} />
              </KalshiContext.Provider>
            </PlayersContext.Provider>
          ) : tab === 'teams' ? (
            players ? (
              <RankingsView key={league.odds_sport_key} league={league} />
            ) : (
              <StandingsView key={league.odds_sport_key} league={league} />
            )
          ) : (
            data && <OddsAlertsView data={data} league={gender === 'Women' ? 'women' : 'men'} now={now} />
          )}

          <p className="flex items-start gap-2 text-[11px] text-slate-400 font-medium">
            <Info className="w-3.5 h-3.5 mt-px shrink-0" />
            <span>
              Odds are a once-a-day snapshot from {data?.sources.odds} and move quickly — confirm the line with the
              sportsbook before betting. Predictions start from the sportsbooks&apos; average win probability (vig
              removed) and adjust it with{' '}
              {players
                ? 'a ranking-points model (each player’s share of the two players’ ATP/WTA ranking points)'
                : 'a season-records model (scoring margin, win–loss and home/road records, current streak, home court)'}
              ; a lean is shown only when that estimate beats the best available price. These are estimates, not
              guarantees or betting advice — please bet responsibly. {players ? 'Rankings' : 'Records'} from{' '}
              {data?.sources.records}.
            </span>
          </p>
        </>
      )}
    </div>
  );
}
