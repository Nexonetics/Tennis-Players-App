import React from 'react';
import Link from 'next/link';
import { ArrowRight } from 'lucide-react';
import type { UnifiedAthlete } from '@/types';
import { AthleteImage } from '@/components/ui/AthleteImage';
import { better, extraStr, moneyValue, splitStyle, type Slot } from '@/lib/compareStats';
import { athleteSlug, formatMonthYear } from '@/lib/format';
import { hasProfile, playerHref } from '@/lib/kalshiPlayers';
import { formatRank, isRanked } from '@/lib/sports';

const countryText = (p: UnifiedAthlete) => (p.country !== 'Unknown' ? p.country : null);
const formText = (p: UnifiedAthlete) => (p.recentForm ? `${p.recentForm.wins}/${p.recentForm.losses}` : null);
const last5Text = (p: UnifiedAthlete) => (p.recentForm ? p.recentForm.last5.split('').join(' ') : null);
const careerHighText = (p: UnifiedAthlete) =>
  isRanked(p.careerHighRank)
    ? `${formatRank(p.careerHighRank)}${p.careerHighDate ? ` (${formatMonthYear(p.careerHighDate)})` : ''}`
    : null;
// Read style from the source record: UnifiedAthlete fills gaps with a default.
const styleOf = (p: UnifiedAthlete) => splitStyle(extraStr(p, 'playing_style'));

interface Row {
  label: string;
  a: string | null;
  b: string | null;
  winner: Slot | null;
}

function buildRows(a: UnifiedAthlete, b: UnifiedAthlete): Row[] {
  const row = (label: string, get: (p: UnifiedAthlete) => string | null, winner: Slot | null = null): Row => ({
    label,
    a: get(a),
    b: get(b),
    winner,
  });
  const ranked = (rank?: number) => (isRanked(rank) ? rank : null);
  // From the source record: UnifiedAthlete fills gaps with an estimate.
  const points = (p: UnifiedAthlete) => Number(extraStr(p, 'points')) || null;
  const prize = (p: UnifiedAthlete) => extraStr(p, 'prize_money');
  const played = (p: UnifiedAthlete) => (p.wins ?? 0) + (p.losses ?? 0) > 0;
  const winRate = (p: UnifiedAthlete) => (played(p) ? (p.winRate ?? null) : null);

  const formPct = (p: UnifiedAthlete) =>
    p.recentForm ? p.recentForm.wins / (p.recentForm.wins + p.recentForm.losses) : null;
  const formDays = a.recentForm?.days ?? b.recentForm?.days;

  return [
    row('Country', countryText),
    row('Rank', (p) => formatRank(p.ranking), better(ranked(a.ranking), ranked(b.ranking), true)),
    row('Points', (p) => points(p)?.toLocaleString() ?? null, better(points(a), points(b))),
    row(
      'Career high',
      careerHighText,
      better(ranked(a.careerHighRank), ranked(b.careerHighRank), true)
    ),
    row(
      `ITF W/L, ${formDays} days`,
      formText,
      better(formPct(a), formPct(b))
    ),
    row('Last 5, newest first', last5Text),
    row('Age', (p) => (p.age ? String(p.age) : null)),
    row('Height', (p) => extraStr(p, 'height')),
    row('Weight', (p) => extraStr(p, 'weight')),
    row('Plays', (p) => styleOf(p)[0]),
    row('Backhand', (p) => styleOf(p)[1]),
    row('Turned pro', (p) => extraStr(p, 'turned_pro')),
    row('Career W/L', (p) => (played(p) ? `${p.wins ?? 0}/${p.losses ?? 0}` : null)),
    row('Win %', (p) => (winRate(p) !== null ? `${winRate(p)}%` : null), better(winRate(a), winRate(b))),
    row('Prize money', prize, better(moneyValue(prize(a)), moneyValue(prize(b)))),
  ].filter((r) => r.a !== null || r.b !== null);
}

/** Side-by-side profile of the two players in a Kalshi match, with links to the full pages. */
export function MatchComparison({ id, a, b }: { id: string; a: UnifiedAthlete; b: UnifiedAthlete }) {
  const params = new URLSearchParams({
    h2h: `${athleteSlug(a)}-vs-${athleteSlug(b)}`,
    sport: 'Tennis',
    gender: a.gender ?? 'Men',
  });
  return (
    <div id={id} className="mt-1 border-t border-slate-100 pt-3">
      <div className="flex items-start justify-between gap-3">
        <Side athlete={a} slot="A" />
        <span className="mt-4 text-lg font-black text-slate-300" aria-hidden="true">
          VS
        </span>
        <Side athlete={b} slot="B" />
      </div>
      <table className="mt-3 w-full table-fixed text-xs">
        <caption className="sr-only">
          {a.name} compared with {b.name}
        </caption>
        <thead className="sr-only">
          <tr>
            <th scope="col">{a.name}</th>
            <th scope="col">Stat</th>
            <th scope="col">{b.name}</th>
          </tr>
        </thead>
        <tbody>
          {buildRows(a, b).map((r) => (
            <tr key={r.label} className="odd:bg-slate-50">
              <td className={`px-2 py-1.5 text-left font-bold tabular-nums break-words ${r.winner === 'A' ? 'text-[#FA2E72]' : 'text-slate-800'}`}>
                {r.a ?? '–'}
                {r.winner === 'A' && <Better />}
              </td>
              <th scope="row" className="w-24 px-1 py-1.5 text-center text-[10px] font-bold uppercase tracking-wide text-slate-500">
                {r.label}
              </th>
              <td className={`px-2 py-1.5 text-right font-bold tabular-nums break-words ${r.winner === 'B' ? 'text-indigo-600' : 'text-slate-800'}`}>
                {r.b ?? '–'}
                {r.winner === 'B' && <Better />}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      <MissingDetailsNote players={[a, b]} />
      {hasProfile(a) && hasProfile(b) && (
      <Link
        href={`/compare?${params.toString()}`}
        className="mt-3 flex items-center justify-center gap-1.5 rounded-full border border-slate-200 px-4 py-2 text-xs font-bold text-slate-700 hover:bg-slate-50"
      >
        Full comparison with ranking history
        <ArrowRight className="w-3.5 h-3.5" aria-hidden="true" />
      </Link>
      )}
    </div>
  );
}

type Pair = [UnifiedAthlete, UnifiedAthlete];

/** The four players of a doubles match, one pair on each side. Every stat is the player's own singles record. */
export function DoublesComparison({ id, a, b }: { id: string; a: Pair; b: Pair }) {
  const players = [...a, ...b];
  const formDays = players.find((p) => p.recentForm)?.recentForm?.days;
  const rows = (
    [
      ['Country', countryText],
      ['Singles rank', (p) => formatRank(p.ranking)],
      ['Career high', careerHighText],
      [`ITF singles W/L, ${formDays} days`, formText],
      ['Last 5, newest first', last5Text],
      ['Age', (p) => (p.age ? String(p.age) : null)],
      ['Height', (p) => extraStr(p, 'height')],
      ['Plays', (p) => styleOf(p)[0]],
    ] as [string, (p: UnifiedAthlete) => string | null][]
  )
    .map(([label, get]) => ({ label, values: players.map(get) }))
    .filter((r) => r.values.some((v) => v !== null));
  const cell = (value: string | null, i: number) => (
    <td key={i} className="px-1 py-1.5 text-center font-bold tabular-nums break-words text-slate-800">
      {value ?? '–'}
    </td>
  );
  return (
    <div id={id} className="mt-1 border-t border-slate-100 pt-3">
      <table className="w-full table-fixed text-[11px] sm:text-xs">
        <caption className="sr-only">
          {a[0].name} and {a[1].name} compared with {b[0].name} and {b[1].name}
        </caption>
        <thead>
          <tr className="align-top">
            {players.map((p, i) => (
              <React.Fragment key={i}>
                {i === 2 && (
                  <td className="w-16 pt-4 text-center text-lg font-black text-slate-300 sm:w-20" aria-hidden="true">
                    VS
                  </td>
                )}
                <th scope="col" className="px-0.5 pb-3">
                  <Side athlete={p} slot={i < 2 ? 'A' : 'B'} compact />
                </th>
              </React.Fragment>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map(({ label, values }) => (
            <tr key={label} className="odd:bg-slate-50">
              {values.slice(0, 2).map(cell)}
              <th scope="row" className="py-1.5 text-center text-[10px] font-bold uppercase text-slate-500">
                {label}
              </th>
              {values.slice(2).map(cell)}
            </tr>
          ))}
        </tbody>
      </table>
      <MissingDetailsNote players={players} />
    </div>
  );
}

/** Says why a player's column is mostly empty. */
function MissingDetailsNote({ players }: { players: UnifiedAthlete[] }) {
  const names = players.filter((p) => !hasProfile(p)).map((p) => p.name);
  if (names.length === 0) return null;
  return (
    <p className="mt-2 text-center text-[11px] text-slate-500">
      No ATP / WTA record for {new Intl.ListFormat('en').format(names)}, so only basic details are available.
    </p>
  );
}

function Better() {
  return (
    <>
      <span className="ml-1 text-[10px]" aria-hidden="true">
        ▲
      </span>
      <span className="sr-only"> (better)</span>
    </>
  );
}

function Side({ athlete, slot, compact = false }: { athlete: UnifiedAthlete; slot: Slot; compact?: boolean }) {
  const className = 'group flex min-w-0 flex-1 flex-col items-center gap-1 text-center';
  const content = (
    <>
      <span className={`h-14 w-14 overflow-hidden rounded-full border-2 bg-slate-200 ${slot === 'A' ? 'border-pink-200' : 'border-indigo-200'}`}>
        <AthleteImage
          src={athlete.imageUrl}
          alt=""
          width={56}
          height={56}
          className="h-full w-full object-cover object-top"
          fallbackLetter={athlete.name.charAt(0)}
        />
      </span>
      <span className={`w-full font-bold text-slate-900 break-words ${compact ? 'text-[10px] sm:text-xs' : 'text-xs'}`}>{athlete.name}</span>
      {hasProfile(athlete) && (
        <span className="text-[11px] font-bold text-slate-500 group-hover:text-brand-pink group-hover:underline">Player details</span>
      )}
    </>
  );
  return hasProfile(athlete) ? (
    <Link href={playerHref(athlete)} className={className}>
      {content}
    </Link>
  ) : (
    <div className={className}>{content}</div>
  );
}
