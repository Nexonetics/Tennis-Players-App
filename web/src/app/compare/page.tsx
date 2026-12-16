'use client';

import React, { useState, useEffect, useRef, Suspense } from 'react';
import { useSearchParams } from 'next/navigation';
import { ArrowLeftRight, X, Search, Loader2, TrendingUp, ChevronDown } from 'lucide-react';
import { UnifiedAthlete, HistoryPoint } from '@/types';
import { searchAthletes, getAthleteById, getAthleteHistory, getAthletesBySport } from '@/lib/localDataService';
import { useSports, GenderType } from '@/context/SportsContext';
import {
  Sport,
  parseSport,
  parseCategory,
  isTeamSport as checkTeamSport,
  getCategoryLabel,
  getSportEmoji,
  formatRank,
  isRanked,
} from '@/lib/sports';
import { formatMonthYear, athleteSlug } from '@/lib/format';
import { useElementWidth } from '@/hooks/useElementWidth';
import { useOverlay } from '@/hooks/useOverlay';
import { useDebouncedValue } from '@/hooks/useDebouncedValue';
import { AthleteImage } from '@/components/ui/AthleteImage';
import { SportPills } from '@/components/ui/SportPills';
import { CategoryToggle } from '@/components/ui/CategoryToggle';

type Slot = 'A' | 'B';

function formatAthleteMeta(athlete: UnifiedAthlete): string {
  const category = getCategoryLabel(athlete.sport, athlete.gender);
  if (checkTeamSport(athlete.sport)) {
    return athlete.country && athlete.country !== athlete.name
      ? `${athlete.country} • ${category} Team`
      : `${category} Team`;
  }
  return `${athlete.country} • ${category}`;
}

// Full class names (not built dynamically) so Tailwind can see them.
const SLOT_STYLES: Record<Slot, { text: string; groupHoverText: string; groupHoverBorder: string; ring: string }> = {
  A: {
    ring: 'border-pink-100',
    text: 'text-[#FA2E72]',
    groupHoverText: 'group-hover:text-[#FA2E72]',
    groupHoverBorder: 'group-hover:border-pink-300',
  },
  B: {
    ring: 'border-indigo-100',
    text: 'text-indigo-600',
    groupHoverText: 'group-hover:text-indigo-600',
    groupHoverBorder: 'group-hover:border-indigo-300',
  },
};

function parseTime(date: string): number | null {
  const t = Date.parse(date);
  return Number.isNaN(t) ? null : t;
}

/**
 * Samples a career history down to `maxPoints` points spread evenly over *time*
 * (histories are often much denser in recent years), falling back to even index
 * spacing when dates can't be parsed.
 */
function sampleTimeline(history: HistoryPoint[], maxPoints: number): HistoryPoint[] {
  if (!history || history.length === 0) return [];
  if (history.length <= maxPoints) return history;

  const times = history.map((p) => parseTime(p.date));
  const first = times[0];
  const last = times[times.length - 1];
  if (times.every((t) => t !== null) && first !== null && last !== null && last > first) {
    const picked = new Set<number>();
    let cursor = 0;
    for (let i = 0; i < maxPoints; i++) {
      const target = first + ((last - first) * i) / (maxPoints - 1);
      // Histories are chronological: advance to the entry closest to the target time.
      while (cursor < history.length - 1 && Math.abs(times[cursor + 1]! - target) <= Math.abs(times[cursor]! - target)) {
        cursor++;
      }
      picked.add(cursor);
    }
    return [...picked].sort((a, b) => a - b).map((i) => history[i]);
  }

  const sampled: HistoryPoint[] = [];
  const step = (history.length - 1) / (maxPoints - 1);
  for (let i = 0; i < maxPoints; i++) {
    sampled.push(history[Math.min(history.length - 1, Math.round(i * step))]);
  }
  return sampled;
}

/** Indices whose labels fit without overlapping (keeps the most recent point's label). */
function visibleLabelIndices(xs: number[], chartPx: number, minGapPx = 30): Set<number> {
  const shown = new Set<number>();
  if (xs.length === 0) return shown;
  if (chartPx <= 0) return new Set(xs.map((_, i) => i));
  let lastPx = Infinity;
  for (let i = xs.length - 1; i >= 0; i--) {
    const px = xs[i] * chartPx;
    if (lastPx - px >= minGapPx) {
      shown.add(i);
      lastPx = px;
    }
  }
  return shown;
}

function numericPoints(points?: string): number | null {
  const n = Number(String(points ?? '').replace(/[^0-9.]/g, ''));
  return Number.isFinite(n) && n > 0 ? n : null;
}

/** Which side wins a stat, or null when it can't be compared / is tied. */
function better(a: number | null | undefined, b: number | null | undefined, lowerIsBetter = false): Slot | null {
  if (a === null || a === undefined || b === null || b === undefined || a === b) return null;
  return (lowerIsBetter ? a < b : a > b) ? 'A' : 'B';
}

/** A raw source-record field as display text, or null when missing/empty. */
function extraStr(athlete: UnifiedAthlete, key: string): string | null {
  const v = athlete.extraInfo?.[key];
  if (v === null || v === undefined) return null;
  const s = String(v).trim();
  return s && s !== '0' ? s : null;
}

/** 'Right-Handed, Two-Handed Backhand' -> ['Right-Handed', 'Two-Handed Backhand'] */
function splitStyle(style?: string): [string | null, string | null] {
  if (!style) return [null, null];
  const [plays, backhand] = style.split(',').map((part) => part.trim());
  return [plays || null, backhand || null];
}

function moneyValue(money: string | null): number | null {
  if (!money) return null;
  const n = Number(money.replace(/[^0-9.]/g, ''));
  return Number.isFinite(n) && n > 0 ? n : null;
}

interface HeroAthleteProps {
  athlete: UnifiedAthlete | null;
  slot: Slot;
  sport: Sport;
  onChange: () => void;
}

/** One side of the head-to-head header; clicking it opens the picker for that slot. */
function HeroAthlete({ athlete, slot, sport, onChange }: HeroAthleteProps) {
  const styles = SLOT_STYLES[slot];
  const isTeam = checkTeamSport(sport);
  const entityLabel = isTeam ? 'Team' : 'Player';
  const [first, ...rest] = (athlete?.name ?? '').trim().split(' ');
  const last = rest.join(' ');
  const code = athlete?.countryCode && athlete.countryCode !== 'UNK' ? athlete.countryCode : athlete?.country;
  const rank = athlete && isRanked(athlete.ranking) ? `Rank #${athlete.ranking}` : 'Unranked';
  return (
    <button
      type="button"
      onClick={onChange}
      aria-label={athlete ? `Change ${entityLabel.toLowerCase()} ${slot} (${athlete.name})` : `Select ${entityLabel.toLowerCase()} ${slot}`}
      className="group flex flex-col items-center text-center gap-2 sm:gap-3 flex-1 min-w-0 p-1 sm:p-2 rounded-2xl cursor-pointer transition-transform active:scale-[0.98]"
    >
      <div
        className={`w-20 h-20 sm:w-28 sm:h-28 rounded-full overflow-hidden border-4 ${styles.ring} ${styles.groupHoverBorder} shadow-sm bg-slate-200 flex items-center justify-center shrink-0 transition-colors`}
      >
        {athlete ? (
          <AthleteImage
            src={athlete.imageUrl}
            alt={athlete.name}
            width={112}
            height={112}
            className="object-cover object-top w-full h-full"
            fallbackLetter={athlete.name.charAt(0)}
            fallbackClassName="text-2xl sm:text-3xl"
          />
        ) : (
          <Loader2 className="w-6 h-6 text-slate-400 animate-spin" />
        )}
      </div>
      <div className="min-w-0 w-full">
        {!athlete ? (
          <div className="text-sm sm:text-base font-bold text-slate-400">
            Select {entityLabel} {slot}
          </div>
        ) : !isTeam && last ? (
          <>
            <div className="text-xs sm:text-sm font-semibold text-slate-500 truncate">{first}</div>
            <div
              className={`text-base sm:text-2xl font-extrabold text-slate-900 uppercase tracking-tight leading-tight truncate ${styles.groupHoverText} transition-colors`}
            >
              {last}
            </div>
          </>
        ) : (
          <div
            className={`text-base sm:text-2xl font-extrabold text-slate-900 leading-tight truncate ${styles.groupHoverText} transition-colors`}
          >
            {athlete.name}
          </div>
        )}
        {athlete && (
          <div className={`mt-1 text-[11px] sm:text-xs font-bold ${styles.text} truncate`}>
            {isTeam ? formatAthleteMeta(athlete) : `${code} · ${rank}`}
          </div>
        )}
      </div>
      <span
        className={`inline-flex items-center gap-1 rounded-full border border-slate-200 bg-white px-2.5 py-1 text-[11px] font-bold text-slate-500 shadow-2xs ${styles.groupHoverText} transition-colors`}
      >
        Change {entityLabel}
        <ChevronDown className="w-3.5 h-3.5" aria-hidden="true" />
      </span>
    </button>
  );
}

/** Loads an athlete's ranking history; ignores responses for athletes no longer shown. */
function useAthleteHistory(athlete: UnifiedAthlete | null): HistoryPoint[] {
  const key = athlete ? `${athlete.sport}|${athlete.id}` : '';
  const [state, setState] = useState<{ key: string; points: HistoryPoint[] }>({ key: '', points: [] });

  useEffect(() => {
    if (!athlete) return;
    let cancelled = false;
    getAthleteHistory(athlete.id, athlete.sport)
      .then((points) => {
        if (!cancelled) setState({ key, points: points || [] });
      })
      .catch((err) => console.error('Failed to load ranking history', err));
    return () => {
      cancelled = true;
    };
  }, [athlete, key]);

  return state.key === key ? state.points : [];
}

function ComparePageContent() {
  const searchParams = useSearchParams();
  const { sport, gender, setSport, setGender } = useSports();
  const isTeamSport = checkTeamSport(sport);
  const categoryLabel = getCategoryLabel(sport, gender);
  const entitySingular = isTeamSport ? 'Team' : 'Athlete';
  const entityPlural = isTeamSport ? 'Teams' : 'Athletes';

  // ?h2h=jannik-sinner-vs-carlos-alcaraz mirrors the match-up (so links, shares and refreshes keep it).
  // Older ?player1=<id>&player2=<id> links still work and are rewritten to ?h2h= once loaded.
  // A link applies until the user switches sport or category.
  const [h2hSlug1 = '', h2hSlug2 = ''] = (searchParams.get('h2h') || '').split('-vs-');
  const urlLink1 = h2hSlug1 || searchParams.get('player1') || '';
  const urlLink2 = h2hSlug2 || searchParams.get('player2') || '';
  const urlSportParam = parseSport(searchParams.get('sport'));
  const [ignoredLink, setIgnoredLink] = useState<string | null>(null);
  const linkActive =
    Boolean(urlLink1 || urlLink2) &&
    `${urlLink1}|${urlLink2}` !== ignoredLink &&
    (!urlSportParam || urlSportParam === sport);
  const link1 = linkActive ? urlLink1 : '';
  const link2 = linkActive ? urlLink2 : '';

  const [selection, setSelection] = useState<{
    sport: Sport;
    gender: GenderType;
    a: UnifiedAthlete | null;
    b: UnifiedAthlete | null;
  }>({
    sport,
    gender,
    a: null,
    b: null,
  });
  // Never show players from a previously selected sport or category while the new defaults load.
  const playerA = selection.sport === sport && selection.gender === gender ? selection.a : null;
  const playerB = selection.sport === sport && selection.gender === gender ? selection.b : null;

  // Lets the URL-driven loader skip a match-up that is already on screen (e.g. one we just wrote to the URL).
  const selectionRef = useRef(selection);
  useEffect(() => {
    selectionRef.current = selection;
  }, [selection]);

  const historyA = useAthleteHistory(playerA);
  const historyB = useAthleteHistory(playerB);

  const [searchSlot, setSearchSlot] = useState<Slot | null>(null);
  const [searchQuery, setSearchQuery] = useState('');
  const trimmedSearch = searchQuery.trim();
  const debouncedSearch = useDebouncedValue(trimmedSearch, 200);
  const [searchState, setSearchState] = useState<{ key: string; items: UnifiedAthlete[] }>({ key: '', items: [] });

  // Narrow charts get fewer sampled points so the rank labels don't collide.
  const [chartRef, chartWidth] = useElementWidth<HTMLDivElement>();
  const maxTimelinePoints = chartWidth > 0 && chartWidth < 520 ? 6 : 12;

  const closeSearchModal = () => {
    setSearchSlot(null);
    setSearchQuery('');
  };
  useOverlay(searchSlot !== null, closeSearchModal);

  const clearLinkedPlayer = () => {
    if (!urlLink1 && !urlLink2) return;
    setIgnoredLink(`${urlLink1}|${urlLink2}`);
    const url = new URL(window.location.href);
    url.searchParams.delete('h2h');
    url.searchParams.delete('player1');
    url.searchParams.delete('player2');
    window.history.replaceState(null, '', url.toString());
  };

  const handleSportChange = (nextSport: Sport) => {
    clearLinkedPlayer();
    closeSearchModal();
    setSport(nextSport);
  };

  const handleGenderChange = (nextGender: GenderType) => {
    clearLinkedPlayer();
    closeSearchModal();
    setGender(nextGender);
  };

  // Match-up from the URL (name slugs or ids); any missing side falls back to the best-ranked peer in the category.
  useEffect(() => {
    const current = selectionRef.current;
    const matchesLink = (athlete: UnifiedAthlete | null, link: string) =>
      !!athlete && (athleteSlug(athlete) === link || athlete.id === link);
    if (
      link1 &&
      link2 &&
      current.sport === sport &&
      current.gender === gender &&
      matchesLink(current.a, link1) &&
      matchesLink(current.b, link2)
    ) {
      return;
    }

    let cancelled = false;
    (async () => {
      try {
        // A link is a name slug (preferring the active category) or, for older links, an id.
        const loadLinked = async (link: string) => {
          if (!link) return null;
          const named = (await getAthletesBySport(sport)).filter((x) => athleteSlug(x) === link);
          const athlete =
            named.find((x) => parseCategory(x.gender) === gender) ?? named[0] ?? (await getAthleteById(link, sport));
          return athlete && athlete.sport === sport ? athlete : null;
        };
        let a = await loadLinked(link1);
        let b = await loadLinked(link2);

        // Strictly enforce same-category matchups: align category to a deep-linked profile.
        const linkedGender = a ? parseCategory(a.gender) : null;
        if (linkedGender && linkedGender !== gender) {
          if (!cancelled) setGender(linkedGender);
          return;
        }

        const activeGender = linkedGender ?? gender;
        if (b && ((parseCategory(b.gender) ?? activeGender) !== activeGender || b.id === a?.id)) b = null;

        if (!a || !b) {
          const pool = await searchAthletes({ sport, gender: activeGender, pageSize: 3 });
          const items = pool.items || [];
          a = a ?? items.find((p) => p.id !== b?.id) ?? null;
          b = b ?? items.find((p) => p.id !== a?.id) ?? null;
        }
        if (!cancelled) setSelection({ sport, gender: activeGender, a, b });
      } catch (err) {
        console.error('Failed loading players for compare', err);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [sport, link1, link2, gender, setGender]);

  // Keep the URL in step with the match-up on screen (picks, swaps and defaults): ?h2h=<a>-vs-<b> first.
  useEffect(() => {
    if (!playerA || !playerB) return;
    const h2h = `${athleteSlug(playerA)}-vs-${athleteSlug(playerB)}`;
    const url = new URL(window.location.href);
    if (url.searchParams.get('h2h') === h2h && !url.searchParams.has('player1') && !url.searchParams.has('player2')) {
      return;
    }
    const params = new URLSearchParams({ h2h });
    url.searchParams.forEach((value, key) => {
      if (!['h2h', 'player1', 'player2'].includes(key)) params.set(key, value);
    });
    url.search = params.toString();
    window.history.replaceState(null, '', url.toString());
  }, [playerA, playerB]);

  // Athlete/team picker search (debounced, strictly scoped to active sport + category)
  const searchKeyPrefix = `${sport}|${gender}|`;
  const searchKey = `${searchKeyPrefix}${debouncedSearch}`;
  useEffect(() => {
    if (!debouncedSearch) return;
    let cancelled = false;
    searchAthletes({ sport, gender, query: debouncedSearch, pageSize: 12 })
      .then((data) => {
        if (!cancelled) setSearchState({ key: searchKey, items: data.items || [] });
      })
      .catch((err) => console.error('Athlete search failed', err));
    return () => {
      cancelled = true;
    };
  }, [sport, gender, debouncedSearch, searchKey]);

  const isSearching = trimmedSearch !== '' && searchState.key !== `${searchKeyPrefix}${trimmedSearch}`;
  const searchResults = trimmedSearch && searchState.key.startsWith(searchKeyPrefix) ? searchState.items : [];
  const otherSelected = searchSlot === 'A' ? playerB : playerA;

  const selectAthlete = (athlete: UnifiedAthlete) => {
    if ((parseCategory(athlete.gender) ?? gender) !== gender) return;
    setSelection((s) => {
      const samePool = s.sport === sport && s.gender === gender;
      return {
        sport,
        gender,
        a: searchSlot === 'A' ? athlete : samePool ? s.a : null,
        b: searchSlot === 'B' ? athlete : samePool ? s.b : null,
      };
    });
    closeSearchModal();
  };

  const swapPlayers = () => setSelection((s) => ({ ...s, a: s.b, b: s.a }));

  // --- Chart geometry -------------------------------------------------------
  const timelineA = sampleTimeline(historyA, maxTimelinePoints);
  const timelineB = sampleTimeline(historyB, maxTimelinePoints);
  const hasHistory = timelineA.length > 0 || timelineB.length > 0;

  const allRanks = [...timelineA, ...timelineB].map((h) => h.ranking).filter(isRanked);
  if (playerA && isRanked(playerA.ranking)) allRanks.push(playerA.ranking);
  if (playerB && isRanked(playerB.ranking)) allRanks.push(playerB.ranking);
  const minRank = allRanks.length > 0 ? Math.min(...allRanks) : 1;
  const maxRank = allRanks.length > 0 ? Math.max(...allRanks) : 10;
  const spanRank = Math.max(1, maxRank - minRank);

  // Place points by date so both careers share one timeline (falls back to index spacing).
  const timesA = timelineA.map((p) => parseTime(p.date));
  const timesB = timelineB.map((p) => parseTime(p.date));
  const validTimes = [...timesA, ...timesB].filter((t): t is number => t !== null);
  const minT = validTimes.length ? Math.min(...validTimes) : 0;
  const maxT = validTimes.length ? Math.max(...validTimes) : 0;
  const useTimeAxis = validTimes.length === timesA.length + timesB.length && maxT > minT;

  const svgW = 800;
  const svgH = 160;
  const padX = 40;
  const padY = 25;
  const usableW = svgW - 2 * padX;
  const usableH = svgH - 2 * padY;

  const toPoints = (timeline: HistoryPoint[], times: (number | null)[]) =>
    timeline.map((pt, i) => {
      const t = times[i];
      const x =
        useTimeAxis && t !== null
          ? padX + ((t - minT) / (maxT - minT)) * usableW
          : timeline.length === 1
            ? svgW / 2
            : padX + (i / (timeline.length - 1)) * usableW;
      const rank = isRanked(pt.ranking) ? pt.ranking : maxRank;
      const y = padY + ((rank - minRank) / spanRank) * usableH;
      return { x, y, pt };
    });

  const pointsA = toPoints(timelineA, timesA);
  const pointsB = toPoints(timelineB, timesB);
  const labelsA = visibleLabelIndices(pointsA.map((p) => p.x / svgW), chartWidth);
  const labelsB = visibleLabelIndices(pointsB.map((p) => p.x / svgW), chartWidth);
  const toPath = (pts: { x: number; y: number }[]) =>
    pts.map((p, i) => `${i === 0 ? 'M' : 'L'} ${p.x.toFixed(1)} ${p.y.toFixed(1)}`).join(' ');
  const pathA = toPath(pointsA);
  const pathB = toPath(pointsB);

  const axisLabels = useTimeAxis
    ? [minT, (minT + maxT) / 2, maxT].map((t) => formatMonthYear(new Date(t).toISOString().slice(0, 10)))
    : [];

  // --- Bio rows (ATP head-to-head order) ------------------------------------
  type StatRow = { label: string; a: React.ReactNode; b: React.ReactNode; winner: Slot | null };
  const statRows: StatRow[] = [];
  if (playerA && playerB) {
    const [playsA, backhandA] = splitStyle(playerA.playingStyle);
    const [playsB, backhandB] = splitStyle(playerB.playingStyle);
    const prizeA = extraStr(playerA, 'prize_money');
    const prizeB = extraStr(playerB, 'prize_money');
    const hasWL = (p: UnifiedAthlete) => typeof p.wins === 'number' && typeof p.losses === 'number' && p.wins + p.losses > 0;
    const highA = playerA.careerHighRank ?? playerA.ranking;
    const highB = playerB.careerHighRank ?? playerB.ranking;
    const careerHigh = (p: UnifiedAthlete, high: number) =>
      isRanked(high) ? (
        <>
          {formatRank(high)}
          {p.careerHighDate && (
            <span className="text-[10px] sm:text-xs font-normal text-slate-500 ml-1 whitespace-nowrap">
              ({formatMonthYear(p.careerHighDate)})
            </span>
          )}
        </>
      ) : null;

    const add = (label: string, a: React.ReactNode, b: React.ReactNode, winner: Slot | null = null) => {
      const empty = (v: React.ReactNode) => v === null || v === undefined || v === '';
      if (empty(a) && empty(b)) return;
      statRows.push({ label, a: empty(a) ? '-' : a, b: empty(b) ? '-' : b, winner });
    };

    add(
      'Rank',
      isRanked(playerA.ranking) ? formatRank(playerA.ranking) : null,
      isRanked(playerB.ranking) ? formatRank(playerB.ranking) : null,
      better(isRanked(playerA.ranking) ? playerA.ranking : null, isRanked(playerB.ranking) ? playerB.ranking : null, true)
    );
    if (!isTeamSport) {
      add('Age', playerA.age, playerB.age);
      add('Height', extraStr(playerA, 'height'), extraStr(playerB, 'height'));
      add('Weight', extraStr(playerA, 'weight'), extraStr(playerB, 'weight'));
      add('Plays', playsA, playsB);
      add('Backhand', backhandA, backhandB);
      add('Turned Pro', extraStr(playerA, 'turned_pro'), extraStr(playerB, 'turned_pro'));
    }
    add(
      'Career High',
      careerHigh(playerA, highA),
      careerHigh(playerB, highB),
      better(isRanked(highA) ? highA : null, isRanked(highB) ? highB : null, true)
    );
    add(
      'Career W/L',
      hasWL(playerA) ? `${playerA.wins}/${playerA.losses}` : null,
      hasWL(playerB) ? `${playerB.wins}/${playerB.losses}` : null,
      better(hasWL(playerA) ? playerA.wins : null, hasWL(playerB) ? playerB.wins : null)
    );
    add(
      'Win %',
      playerA.winRate !== undefined ? `${playerA.winRate}%` : null,
      playerB.winRate !== undefined ? `${playerB.winRate}%` : null,
      better(playerA.winRate, playerB.winRate)
    );
    add('Career Prize Money', prizeA, prizeB, better(moneyValue(prizeA), moneyValue(prizeB)));
    add('Points', playerA.points, playerB.points, better(numericPoints(playerA.points), numericPoints(playerB.points)));
  }

  return (
    <div className="flex flex-col gap-5 sm:gap-6 w-full max-w-6xl mx-auto pb-12">
      <h1 className="sr-only">Compare {entityPlural}</h1>

      {/* Sport Selector & Category Switcher */}
      <div className="flex flex-col xl:flex-row xl:items-center justify-between gap-3">
        <SportPills value={sport} onChange={handleSportChange} />
        <CategoryToggle
          sport={sport}
          value={gender}
          onChange={handleGenderChange}
          className="w-full sm:w-auto self-start xl:self-auto shrink-0"
        />
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-12 gap-5 sm:gap-6">
        {/* Left Info Panel (desktop only — on phones the selectors explain themselves) */}
        <div className="hidden lg:flex lg:col-span-3 flex-col gap-4">
          <div className="bg-white rounded-3xl p-5 sm:p-6 border border-slate-100 shadow-xs flex flex-col gap-4 sm:gap-5 lg:sticky lg:top-4">
            <h3 className="flex items-center gap-2 text-base sm:text-lg font-bold text-slate-800 mb-0.5">
              <span aria-hidden="true">{getSportEmoji(sport)}</span> {entitySingular} Comparison
            </h3>

            <div className="flex flex-col gap-3 sm:gap-4 text-xs font-medium text-slate-600">
              <p>
                Select any two {categoryLabel.toLowerCase()} {sport.toLowerCase()} {entityPlural.toLowerCase()} to compare
                their profile stats and ranking history timelines.
              </p>
              <div className="p-3 bg-pink-50 rounded-2xl border border-pink-100 text-[#FA2E72] font-semibold text-xs">
                💡 Tip: Click a {entitySingular.toLowerCase()}&apos;s photo or name to change them, or use the swap button to flip sides.
              </div>
            </div>
          </div>
        </div>

        {/* Right Main Content */}
        <div className="lg:col-span-9 flex flex-col gap-5 sm:gap-6">
          {/* Head-to-head card — the hero doubles as the player picker */}
          <div className="bg-white rounded-3xl p-4 sm:p-6 border border-slate-100 shadow-xs flex flex-col gap-5 sm:gap-6">
            <div className="flex items-center justify-between gap-2">
              <h3 className="flex items-center gap-2 text-base sm:text-lg font-bold text-slate-800">
                <span aria-hidden="true">📈</span> {entitySingular} Head-to-Head
              </h3>
              <span className="px-2.5 py-0.5 rounded-full bg-pink-50 border border-pink-100 text-[11px] font-bold text-[#E02263] shrink-0">
                {categoryLabel}
              </span>
            </div>

            {/* Hero — ATP-style header: click a side to change it, swap in the middle */}
            <div className="rounded-2xl bg-gradient-to-b from-slate-50 to-white border border-slate-100 px-2 py-4 sm:px-8 sm:py-6">
              <div className="flex items-start justify-between gap-1 sm:gap-6">
                <HeroAthlete athlete={playerA} slot="A" sport={sport} onChange={() => setSearchSlot('A')} />
                <div className="self-start flex flex-col items-center gap-2 shrink-0 mt-1.5 sm:mt-5">
                  <span className="text-2xl sm:text-4xl font-black text-slate-300 tracking-tight">VS</span>
                  <button
                    type="button"
                    onClick={swapPlayers}
                    disabled={!playerA || !playerB}
                    aria-label={`Swap ${entityPlural.toLowerCase()}`}
                    title={`Swap ${entityPlural.toLowerCase()}`}
                    className="w-9 h-9 rounded-full border border-slate-200 bg-white shadow-2xs flex items-center justify-center text-slate-400 hover:text-[#FA2E72] hover:border-pink-200 hover:bg-pink-50 active:bg-pink-50 transition-colors cursor-pointer disabled:opacity-40 disabled:cursor-default disabled:hover:bg-white disabled:hover:text-slate-400"
                  >
                    <ArrowLeftRight className="w-4 h-4" />
                  </button>
                </div>
                <HeroAthlete athlete={playerB} slot="B" sport={sport} onChange={() => setSearchSlot('B')} />
              </div>
            </div>

            {playerA && playerB && (
              <>
                {/* Stats Table — the better value in each row is highlighted */}
                <div className="flex flex-col text-xs sm:text-sm">
                  <div className="bg-slate-50 rounded-xl px-3 sm:px-4 py-2 mb-2 text-[10px] sm:text-xs font-bold text-slate-500 uppercase tracking-wider">
                    Bio
                  </div>

                  {statRows.map((row, i) => (
                    <div
                      key={row.label}
                      className={`grid grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] items-center py-2.5 sm:py-3 px-2 sm:px-4 rounded-lg ${
                        i % 2 === 1 ? 'bg-slate-50/70' : ''
                      }`}
                    >
                      <div
                        className={`text-left font-bold break-words pr-1 tabular-nums ${
                          row.winner === 'A' ? 'text-[#FA2E72]' : 'text-slate-800'
                        }`}
                      >
                        {row.winner === 'A' && <span className="sr-only">Better: </span>}
                        {row.a}
                        {row.winner === 'A' && (
                          <span className="ml-1 text-[10px]" aria-hidden="true">
                            ▲
                          </span>
                        )}
                      </div>
                      <div className="text-center text-[10px] sm:text-[11px] font-bold uppercase tracking-wider text-slate-400 px-2 max-w-[6.5rem] sm:max-w-none">
                        {row.label}
                      </div>
                      <div
                        className={`text-right font-bold break-words pl-1 tabular-nums ${
                          row.winner === 'B' ? 'text-indigo-600' : 'text-slate-800'
                        }`}
                      >
                        {row.winner === 'B' && (
                          <span className="mr-1 text-[10px]" aria-hidden="true">
                            ▲
                          </span>
                        )}
                        {row.winner === 'B' && <span className="sr-only">Better: </span>}
                        {row.b}
                      </div>
                    </div>
                  ))}
                </div>

                {/* Ranking Timeline Comparison Chart */}
                <div className="mt-2">
                  <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-2 mb-3 px-1">
                    <span className="text-[10px] sm:text-xs font-bold text-slate-500 uppercase tracking-wider">
                      Historical Ranking Comparison
                    </span>
                    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 sm:gap-4 text-xs font-bold">
                      <span className="flex items-center gap-1.5">
                        <span className="w-2.5 h-2.5 rounded-full bg-[#FA2E72] shrink-0"></span> {playerA.name}
                      </span>
                      <span className="flex items-center gap-1.5">
                        <span className="w-2.5 h-2.5 rounded-full bg-indigo-600 shrink-0"></span> {playerB.name}
                      </span>
                    </div>
                  </div>

                  <div
                    ref={chartRef}
                    className="w-full bg-slate-50 rounded-2xl border border-slate-100 relative p-3 sm:p-4 flex flex-col"
                  >
                    {!hasHistory ? (
                      <div className="h-40 sm:h-44 flex flex-col items-center justify-center gap-2 text-slate-400 text-xs font-semibold">
                        <TrendingUp className="w-8 h-8 opacity-40" />
                        Ranking history isn&apos;t available for these athletes.
                      </div>
                    ) : (
                      <>
                        <div className="flex justify-between text-[10px] sm:text-[11px] font-bold text-slate-400 mb-5">
                          <span>Rank #{minRank} (Top)</span>
                          <span>Higher Line = Better Rank</span>
                        </div>

                        <div className="relative w-full h-40 sm:h-44">
                          <svg
                            viewBox={`0 0 ${svgW} ${svgH}`}
                            className="w-full h-full overflow-visible pointer-events-none"
                            preserveAspectRatio="none"
                            aria-hidden="true"
                          >
                            {pathA && (
                              <path
                                d={pathA}
                                fill="none"
                                stroke="#FA2E72"
                                strokeWidth="3"
                                strokeLinecap="round"
                                strokeLinejoin="round"
                                vectorEffect="non-scaling-stroke"
                              />
                            )}
                            {pathB && (
                              <path
                                d={pathB}
                                fill="none"
                                stroke="#4F46E5"
                                strokeWidth="3"
                                strokeLinecap="round"
                                strokeLinejoin="round"
                                vectorEffect="non-scaling-stroke"
                              />
                            )}
                          </svg>

                          <div className="absolute inset-0 pointer-events-none">
                            {pointsA.map((cp, i) => (
                              // Zero-size anchor on the data point: the dot is centred on it and the label sits above,
                              // so the label's height never pushes the dot off the line.
                              <div
                                key={`a-${i}`}
                                className="absolute"
                                style={{ left: `${(cp.x / svgW) * 100}%`, top: `${(cp.y / svgH) * 100}%` }}
                              >
                                <div className="absolute w-2.5 h-2.5 sm:w-3 sm:h-3 -translate-x-1/2 -translate-y-1/2 rounded-full bg-[#FA2E72] border-2 border-white shadow-xs"></div>
                                {labelsA.has(i) && (
                                <span className="absolute bottom-2 sm:bottom-2.5 -translate-x-1/2 text-[10px] sm:text-[9px] font-extrabold text-[#FA2E72] bg-white/90 backdrop-blur-xs px-1 rounded shadow-2xs border border-pink-100 whitespace-nowrap">
                                  #{cp.pt.ranking}
                                </span>
                                )}
                              </div>
                            ))}

                            {pointsB.map((cp, i) => (
                              <div
                                key={`b-${i}`}
                                className="absolute"
                                style={{ left: `${(cp.x / svgW) * 100}%`, top: `${(cp.y / svgH) * 100}%` }}
                              >
                                <div className="absolute w-2.5 h-2.5 sm:w-3 sm:h-3 -translate-x-1/2 -translate-y-1/2 rounded-full bg-[#4F46E5] border-2 border-white shadow-xs"></div>
                                {labelsB.has(i) && (
                                <span className="absolute top-2 sm:top-2.5 -translate-x-1/2 text-[10px] sm:text-[9px] font-extrabold text-[#4F46E5] bg-white/90 backdrop-blur-xs px-1 rounded shadow-2xs border border-indigo-100 whitespace-nowrap">
                                  #{cp.pt.ranking}
                                </span>
                                )}
                              </div>
                            ))}
                          </div>
                        </div>

                        {/* Shared time axis */}
                        {axisLabels.length > 0 && (
                          <div className="flex justify-between mt-6 px-[5%] text-[10px] sm:text-[11px] font-bold text-slate-400">
                            {axisLabels.map((label, i) => (
                              <span key={i} className={i === 0 ? '-translate-x-1/2' : i === 2 ? 'translate-x-1/2' : ''}>
                                {label}
                              </span>
                            ))}
                          </div>
                        )}
                      </>
                    )}
                  </div>
                </div>
              </>
            )}
          </div>
        </div>
      </div>

      {/* Athlete Search Modal — bottom sheet on phones, centered dialog from tablet up */}
      {searchSlot && (
        <div
          className="fixed inset-0 z-50 bg-slate-900/50 backdrop-blur-sm flex items-end sm:items-center justify-center sm:p-4 animate-fade-in"
          onClick={closeSearchModal}
        >
          <div
            role="dialog"
            aria-modal="true"
            aria-labelledby="compare-search-title"
            onClick={(e) => e.stopPropagation()}
            className="bg-white rounded-t-3xl sm:rounded-3xl p-5 sm:p-6 pb-[calc(1.25rem+env(safe-area-inset-bottom))] sm:pb-6 w-full sm:max-w-lg shadow-xl border border-slate-100 flex flex-col gap-4 h-[85dvh] sm:h-auto sm:max-h-[85vh] animate-slide-up"
          >
            {/* Grab handle */}
            <div className="sm:hidden mx-auto -mt-2 h-1.5 w-10 rounded-full bg-slate-200" aria-hidden="true" />

            <div className="flex items-center justify-between border-b border-slate-100 pb-3 gap-2">
              <div className="flex items-center gap-2 min-w-0">
                <h3 id="compare-search-title" className="font-bold text-slate-900 text-base truncate">
                  Select {entitySingular} {searchSlot}
                </h3>
                <span className="px-2.5 py-0.5 rounded-full bg-pink-50 border border-pink-100 text-[11px] font-bold text-[#E02263] shrink-0">
                  {categoryLabel}
                </span>
              </div>
              <button
                onClick={closeSearchModal}
                className="p-2 -mr-1 hover:bg-slate-100 active:bg-slate-100 rounded-full text-slate-400 hover:text-slate-700 cursor-pointer shrink-0"
                aria-label="Close"
              >
                <X className="w-5 h-5" />
              </button>
            </div>

            <div className="relative">
              {isSearching ? (
                <Loader2 className="absolute left-3.5 top-1/2 -translate-y-1/2 w-4 h-4 text-[#FA2E72] animate-spin" />
              ) : (
                <Search className="absolute left-3.5 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400" />
              )}
              <input
                type="text"
                inputMode="search"
                enterKeyHint="search"
                autoComplete="off"
                aria-label={`Search ${categoryLabel} ${sport} ${entityPlural.toLowerCase()}`}
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder={`Search ${categoryLabel.toLowerCase()} ${entitySingular.toLowerCase()} by name...`}
                className="w-full bg-slate-50 border border-slate-200 rounded-full py-2.5 pl-9.5 pr-4 text-base sm:text-sm focus:outline-none focus:border-[#FA2E72] focus:bg-white"
                autoFocus
              />
            </div>

            <div
              className={`flex-1 min-h-0 sm:flex-none sm:max-h-72 overflow-y-auto overscroll-contain flex flex-col gap-1 -mx-2 px-2 transition-opacity ${
                isSearching && searchResults.length > 0 ? 'opacity-60' : ''
              }`}
            >
              {!trimmedSearch ? (
                <div className="py-8 text-center text-sm text-slate-400">
                  Type a name to search {categoryLabel.toLowerCase()} {sport.toLowerCase()} {entityPlural.toLowerCase()}...
                </div>
              ) : searchResults.length === 0 ? (
                isSearching ? (
                  <div className="py-8 flex justify-center">
                    <Loader2 className="w-6 h-6 text-[#FA2E72] animate-spin" />
                  </div>
                ) : (
                  <div className="py-8 text-center text-sm text-slate-400">
                    No {categoryLabel.toLowerCase()} {entityPlural.toLowerCase()} match &quot;{trimmedSearch}&quot;.
                  </div>
                )
              ) : (
                searchResults.map((athlete) => {
                  const isOther = otherSelected?.id === athlete.id;
                  return (
                    <button
                      type="button"
                      key={athlete.id}
                      disabled={isOther}
                      onClick={() => selectAthlete(athlete)}
                      className="w-full text-left p-3 rounded-2xl hover:bg-pink-50 active:bg-pink-50 flex items-center justify-between cursor-pointer transition-colors active:scale-[0.98] disabled:opacity-50 disabled:cursor-not-allowed disabled:hover:bg-transparent"
                    >
                      <div className="flex items-center gap-3 min-w-0">
                        <div className="w-10 h-10 rounded-full bg-slate-200 overflow-hidden shrink-0 flex items-center justify-center font-bold text-xs">
                          <AthleteImage
                            src={athlete.imageUrl}
                            alt={athlete.name}
                            width={40}
                            height={40}
                            className="object-cover w-full h-full"
                            fallbackLetter={athlete.name.charAt(0)}
                            fallbackClassName="text-sm"
                          />
                        </div>
                        <div className="min-w-0">
                          <div className="font-bold text-slate-800 text-sm truncate">{athlete.name}</div>
                          <div className="text-xs text-slate-400 truncate">{formatAthleteMeta(athlete)}</div>
                        </div>
                      </div>
                      <div className="text-xs font-bold text-[#FA2E72] shrink-0 pl-2">
                        {isOther ? 'Already selected' : isRanked(athlete.ranking) ? `Rank #${athlete.ranking}` : 'Unranked'}
                      </div>
                    </button>
                  );
                })
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  );
}

export default function ComparePage() {
  return (
    <Suspense
      fallback={
        <div className="flex flex-col items-center justify-center py-20 gap-3">
          <Loader2 className="w-8 h-8 text-[#FA2E72] animate-spin" />
          <span className="text-xs text-slate-400">Loading compare tool...</span>
        </div>
      }
    >
      <ComparePageContent />
    </Suspense>
  );
}
