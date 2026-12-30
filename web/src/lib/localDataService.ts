import {
  TennisPlayer,
  TableTennisPlayer,
  FootballTeam,
  BasketballClub,
  UnifiedAthlete,
  HistoryPoint,
  CollegeBasketballData,
  KalshiGameDetail,
  KalshiPrices,
  KalshiTennisBoard,
  KalshiTennisPlayersFile,
} from '@/types';
import { API_BASE_URL } from './api';

/** Union of the raw JSON record shapes across all sports (only some fields exist per sport). */
type RawAthleteRecord = Partial<TennisPlayer> &
  Partial<TableTennisPlayer> &
  Partial<FootballTeam> &
  Partial<BasketballClub> & {
    id: number | string;
    points?: number | string;
    style?: string;
  };

/** Synthetic "points" used only for datasets that don't publish real ranking points. */
function estimatePointsFromRank(ranking: number): string {
  if (ranking <= 10) return (12000 - ranking * 800).toLocaleString();
  if (ranking <= 50) return (4000 - ranking * 50).toLocaleString();
  if (ranking < 9999) return Math.max(100, 1500 - ranking * 10).toLocaleString();
  return '500';
}

function hasRealPoints(raw: { points?: unknown } | undefined): boolean {
  const value = raw?.points;
  return value !== undefined && value !== null && value !== '' && Number(value) > 0;
}

/** Numeric value of a formatted points string like "10,350". */
function pointsValue(points?: string): number {
  return Number(String(points ?? '').replace(/[^0-9.]/g, '')) || 0;
}

// In-memory cache for raw parsed JSON data
const dataCache: Record<string, unknown> = {};

// In-memory cache for transformed UnifiedAthlete arrays per sport
const athletesCache: Record<string, UnifiedAthlete[]> = {};
const athleteIdMap: Record<string, UnifiedAthlete> = {};
const historyFileCache: Record<string, Record<string, HistoryPoint[]>> = {};

async function getJsonData<T>(filename: string): Promise<T> {
  if (dataCache[filename]) {
    return dataCache[filename] as T;
  }

  if (typeof window === 'undefined') {
    try {
      // Server/SSG node environment
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const fs = require('fs');
      // eslint-disable-next-line @typescript-eslint/no-require-imports
      const path = require('path');
      const filePath = path.join(process.cwd(), 'public/data/json', filename);
      if (fs.existsSync(filePath)) {
        const fileContent = fs.readFileSync(filePath, 'utf-8');
        const parsed = JSON.parse(fileContent);
        dataCache[filename] = parsed;
        return parsed as T;
      }
    } catch (err) {
      console.error(`Error reading ${filename} from disk:`, err);
    }
  } else {
    const basePath = process.env.NEXT_PUBLIC_BASE_PATH || '';
    const url = `${basePath}/data/json/${filename}`;
    try {
      const res = await fetch(url);
      if (res.ok) {
        const parsed = await res.json();
        dataCache[filename] = parsed;
        return parsed as T;
      }
    } catch (err) {
      console.error(`Error fetching ${filename}:`, err);
    }
  }

  return [] as unknown as T;
}

// Country code helper mapping
const countryCodeMap: Record<string, string> = {
  China: 'CHN',
  'Chinese Taipei': 'TPE',
  Taiwan: 'TPE',
  Japan: 'JPN',
  Germany: 'GER',
  France: 'FRA',
  Italy: 'ITA',
  Spain: 'ESP',
  'United States': 'USA',
  USA: 'USA',
  Brazil: 'BRA',
  Argentina: 'ARG',
  England: 'ENG',
  Serbia: 'SRB',
  Croatia: 'CRO',
  Slovenia: 'SLO',
  Sweden: 'SWE',
  Australia: 'AUS',
  Canada: 'CAN',
  Poland: 'POL',
  Portugal: 'POR',
  Netherlands: 'NED',
  Belgium: 'BEL',
  Switzerland: 'SUI',
  Austria: 'AUT',
  Greece: 'GRE',
  Czechia: 'CZE',
  'Czech Republic': 'CZE',
  'South Korea': 'KOR',
  'Korea Republic': 'KOR',
  India: 'IND',
};

export function getCountryCode(countryName?: string): string {
  if (!countryName) return 'UNK';
  if (countryCodeMap[countryName]) return countryCodeMap[countryName];
  if (countryName.length === 3) return countryName.toUpperCase();
  return countryName.slice(0, 3).toUpperCase();
}

export function calculateAge(birthDate?: string): number | undefined {
  if (!birthDate) return undefined;
  const birth = new Date(birthDate);
  if (isNaN(birth.getTime())) return undefined;
  const today = new Date();
  let age = today.getFullYear() - birth.getFullYear();
  const m = today.getMonth() - birth.getMonth();
  if (m < 0 || (m === 0 && today.getDate() < birth.getDate())) {
    age--;
  }
  return age > 0 ? age : undefined;
}

// Convert raw models into UnifiedAthlete
export function toUnifiedAthlete(
  raw: RawAthleteRecord,
  sport: 'Tennis' | 'Table Tennis' | 'Football' | 'Basketball'
): UnifiedAthlete {
  const idStr = String(raw.id);
  const country = raw.country || raw.city || 'Unknown';
  const countryCode = getCountryCode(country);

  const rawRank = typeof raw.ranking === 'number'
    ? raw.ranking
    : (parseInt(String(raw.ranking), 10) || 0);

  const ranking = rawRank > 0 ? rawRank : 9999;

  const rawHigh = raw.career_high_rank || raw.highest_ranking;
  const parsedHigh = typeof rawHigh === 'number' ? rawHigh : (parseInt(String(rawHigh), 10) || 0);
  const careerHigh = parsedHigh > 0 ? parsedHigh : (ranking < 9999 ? ranking : undefined);

  let winRate: number | undefined;
  if (typeof raw.win_percentage === 'number' && raw.win_percentage > 0) {
    winRate = raw.win_percentage;
  } else if (typeof raw.wins === 'number' && typeof raw.losses === 'number') {
    const total = raw.wins + raw.losses;
    if (total > 0) {
      winRate = Number(((raw.wins / total) * 100).toFixed(1));
    }
  }

  // Determine standardized gender ('Men' vs 'Women')
  let gender: 'Men' | 'Women' = 'Men';
  const rawGender = String(raw.gender || '').toUpperCase();
  const rawCategory = String(raw.category || '').toLowerCase();
  const rawSource = String(raw.source || '').toUpperCase();

  if (
    rawGender === 'F' ||
    rawGender === 'FEMALE' ||
    rawGender === 'WOMEN' ||
    rawCategory.includes('women') ||
    rawCategory.includes('wta') ||
    rawSource.includes('WTA')
  ) {
    gender = 'Women';
  } else {
    gender = 'Men';
  }

  // Real ranking points when the dataset has them, otherwise an estimate from rank
  const points = hasRealPoints(raw) ? Number(raw.points).toLocaleString() : estimatePointsFromRank(ranking);

  return {
    id: idStr,
    sport,
    name: raw.name || 'Unknown',
    country,
    countryCode,
    ranking,
    careerHighRank: careerHigh,
    careerHighDate: raw.career_high_date || raw.highest_ranking_date,
    gender,
    age: calculateAge(raw.birth_date),
    birthDate: raw.birth_date,
    playingStyle: raw.playing_style || raw.style || 'Right Handed',
    winRate,
    wins: raw.wins,
    losses: raw.losses,
    imageUrl: raw.image_url || undefined,
    points,
    extraInfo: raw,
  };
}

const TEAM_NAME_ALIASES: Record<string, string> = {
  china: 'china pr',
  'united states': 'usa',
  'north korea': 'korea dpr',
  'dpr korea': 'korea dpr',
  'south korea': 'korea republic',
  'hong kong': 'hong kong, china',
  brunei: 'brunei darussalam',
  'st. kitts and nevis': 'st kitts and nevis',
  'st. lucia': 'st lucia',
  'st. vincent / grenadines': 'st vincent and the grenadines',
};

const TEAM_SEARCH_SYNONYMS: Record<string, string[]> = Object.entries(TEAM_NAME_ALIASES).reduce(
  (acc, [alias, canonical]) => {
    acc[canonical] = [...(acc[canonical] || []), alias];
    return acc;
  },
  {} as Record<string, string[]>
);

/**
 * Some tennis records carry another player's photo link. They are different people, so keep them all but leave the
 * photo only on the likely owner: Wikipedia file names contain the surname ('Olivo_WMQ22.jpg'), ATP photo codes start
 * with its initial ('c0ow' is Carboni). Otherwise the first keeps it.
 */
function removeBorrowedPhotos(athletes: UnifiedAthlete[]): void {
  const byPhoto = new Map<string, UnifiedAthlete[]>();
  for (const a of athletes) {
    if (a.imageUrl) byPhoto.set(a.imageUrl, [...(byPhoto.get(a.imageUrl) ?? []), a]);
  }
  for (const [url, sharing] of byPhoto) {
    if (sharing.length < 2) continue;
    const initial = /player-gladiator-headshot\/([a-z])/i.exec(url)?.[1].toLowerCase();
    const fileName = url.includes('wikimedia.org') ? url.toLowerCase() : '';
    const surnames = (a: UnifiedAthlete) => a.name.toLowerCase().split(/[\s-]+/).slice(1);
    const fits = (a: UnifiedAthlete) =>
      surnames(a).some((part) => (fileName ? part.length > 2 && fileName.includes(part) : part[0] === initial));
    const owner = sharing.find(fits) ?? sharing[0];
    for (const a of sharing) if (a !== owner) a.imageUrl = undefined;
  }
}

function canonicalTeamKey(name: string): string {
  const lower = name.toLowerCase().trim();
  return TEAM_NAME_ALIASES[lower] ?? lower;
}

function recordTimestamp(ath: UnifiedAthlete): number {
  const raw = ath.extraInfo?.last_updated;
  if (typeof raw !== 'string' || !raw) return 0;
  const t = Date.parse(raw);
  return Number.isNaN(t) ? 0 : t;
}

function pickPreferredRecord(existing: UnifiedAthlete, candidate: UnifiedAthlete): UnifiedAthlete {
  const existingTime = recordTimestamp(existing);
  const candidateTime = recordTimestamp(candidate);
  if (candidateTime !== existingTime) {
    return candidateTime > existingTime ? candidate : existing;
  }
  return candidate.ranking < existing.ranking ? candidate : existing;
}

function matchesSearchQuery(athlete: UnifiedAthlete, rawQ: string, tokens: string[]): boolean {
  const nameLower = athlete.name.toLowerCase();
  const countryLower = athlete.country.toLowerCase();
  const countryCodeLower = athlete.countryCode.toLowerCase();
  const rankStr = String(athlete.ranking);
  const synonyms =
    athlete.sport === 'Football' || athlete.sport === 'Basketball'
      ? TEAM_SEARCH_SYNONYMS[canonicalTeamKey(athlete.name)] || []
      : [];

  const matchesField = (q: string) =>
    nameLower.includes(q) ||
    countryLower.includes(q) ||
    countryCodeLower.includes(q) ||
    rankStr === q ||
    synonyms.some((alias) => alias.includes(q));

  if (matchesField(rawQ)) return true;
  return tokens.every(matchesField);
}

export async function getAthletesBySport(
  sport: 'Tennis' | 'Table Tennis' | 'Football' | 'Basketball',
  genderFilter?: string
): Promise<UnifiedAthlete[]> {
  if (!athletesCache[sport]) {
    let rawList: RawAthleteRecord[] = [];
    if (sport === 'Tennis') {
      rawList = await getJsonData<TennisPlayer[]>('players.json');
    } else if (sport === 'Table Tennis') {
      rawList = await getJsonData<TableTennisPlayer[]>('tt_players.json');
    } else if (sport === 'Football') {
      rawList = await getJsonData<FootballTeam[]>('football_national_teams.json');
    } else if (sport === 'Basketball') {
      // FIBA Basketball National Teams ONLY (matching Flutter app)
      rawList = await getJsonData<RawAthleteRecord[]>('basketball_national_teams.json');
    }

    const converted = rawList.map((item) => toUnifiedAthlete(item, sport));
    if (sport === 'Tennis') removeBorrowedPhotos(converted);

    // Group by gender to ensure strict deduplication & sequential unique ranks per gender
    const menAthletes: UnifiedAthlete[] = [];
    const womenAthletes: UnifiedAthlete[] = [];

    converted.forEach((ath) => {
      if (ath.gender === 'Women') {
        womenAthletes.push(ath);
      } else {
        menAthletes.push(ath);
      }
    });

    const isTeam = sport === 'Football' || sport === 'Basketball';
    const droppedIdAliases: Array<[string, UnifiedAthlete]> = [];

    const cleanGroup = (group: UnifiedAthlete[]): UnifiedAthlete[] => {
      const uniqueList: UnifiedAthlete[] = [];
      const seenIds = new Set<string>();
      const seenImages = new Set<string>();
      const teamByAlias = new Map<string, number>();

      for (const ath of group) {
        const img = ath.imageUrl;
        const isGeneric = !img || img.includes('wikimedia.org') || img.includes('placeholder') || img.includes('default');

        let isDup = false;
        if (ath.id && seenIds.has(ath.id)) {
          isDup = true;
        } else if (img && !isGeneric && seenImages.has(img)) {
          isDup = true;
        }

        if (isDup) continue;

        // Deduplicate known national-team alias duplicates (e.g. "China" vs "China PR" in FIFA Women)
        if (isTeam) {
          const aliasKey = canonicalTeamKey(ath.name);
          const existingIdx = teamByAlias.get(aliasKey);
          if (existingIdx !== undefined) {
            const existing = uniqueList[existingIdx];
            const preferred = pickPreferredRecord(existing, ath);
            const dropped = preferred === existing ? ath : existing;
            if (preferred !== existing) {
              uniqueList[existingIdx] = preferred;
            }
            if (dropped.id) droppedIdAliases.push([dropped.id, preferred]);
            if (ath.id) seenIds.add(ath.id);
            if (img && !isGeneric) seenImages.add(img);
            continue;
          }
          teamByAlias.set(aliasKey, uniqueList.length);
        }

        if (ath.id) seenIds.add(ath.id);
        if (img && !isGeneric) seenImages.add(img);
        uniqueList.push(ath);
      }

      const ranked = uniqueList.filter((a) => a.ranking < 9999);
      const rankedByNameCountry = new Map<string, UnifiedAthlete>();
      for (const a of ranked) {
        const key = `${a.name.trim().toLowerCase()}|${a.country.trim().toLowerCase()}`;
        if (!rankedByNameCountry.has(key)) rankedByNameCountry.set(key, a);
      }

      // Drop unranked (9999) duplicate records when a ranked entry with the exact same name & country exists
      const unranked: UnifiedAthlete[] = [];
      for (const a of uniqueList) {
        if (a.ranking < 9999) continue;
        const key = `${a.name.trim().toLowerCase()}|${a.country.trim().toLowerCase()}`;
        const primary = rankedByNameCountry.get(key);
        if (primary) {
          if (a.id) droppedIdAliases.push([a.id, primary]);
          continue;
        }
        unranked.push(a);
      }

      ranked.sort((a, b) => a.ranking - b.ranking);

      // Re-assign clean sequential ranks. Real ranking points are kept as-is;
      // only datasets without points get an estimate that matches the new rank.
      ranked.forEach((a, idx) => {
        a.ranking = idx + 1;
        if (!hasRealPoints(a.extraInfo)) {
          a.points = estimatePointsFromRank(a.ranking);
        }
      });

      return [...ranked, ...unranked];
    };

    const deduplicated = [...cleanGroup(menAthletes), ...cleanGroup(womenAthletes)];

    athletesCache[sport] = deduplicated;

    // Register aliased IDs from deduplicated records first so legacy links resolve cleanly
    for (const [aliasId, canonical] of droppedIdAliases) {
      athleteIdMap[`${sport}_${aliasId}`] = canonical;
    }

    // Index into global ID map for O(1) detail lookup
    deduplicated.forEach((a) => {
      athleteIdMap[`${sport}_${a.id}`] = a;
      const rawId = a.extraInfo?.id;
      if (rawId !== undefined && rawId !== null && rawId !== '') {
        athleteIdMap[`${sport}_${String(rawId)}`] = a;
      }
    });
  }


  let athletes = athletesCache[sport];

  if (genderFilter) {
    const gLower = genderFilter.toLowerCase().trim();
    if (gLower.includes('wta') || gLower.includes('women') || gLower === 'f') {
      athletes = athletes.filter((a) => a.gender === 'Women');
    } else if (gLower.includes('atp') || gLower.includes('men') || gLower === 'm') {
      athletes = athletes.filter((a) => a.gender === 'Men');
    }
  }

  return athletes;
}

export async function searchAthletes({
  sport = 'Tennis',
  gender,
  query,
  country,
  minRank,
  maxRank,
  sortBy = 'rank',
  page = 1,
  pageSize = 20,
}: {
  sport?: 'Tennis' | 'Table Tennis' | 'Football' | 'Basketball';
  gender?: string;
  query?: string;
  country?: string;
  minRank?: number;
  maxRank?: number;
  sortBy?: 'rank' | 'points' | 'name';
  page?: number;
  pageSize?: number;
}) {
  let list = await getAthletesBySport(sport, gender);

  const isSearchQuery = query && query.trim() !== '';

  // If user is just browsing rankings (no search query & no specific rank bounds),
  // filter out unranked / legacy entries (ranking === 9999) so only valid active ranks show.
  if (!isSearchQuery && minRank === undefined && maxRank === undefined) {
    list = list.filter((a) => a.ranking < 9999);
  }

  if (isSearchQuery) {
    const rawQ = query!.toLowerCase().trim();
    const tokens = rawQ.split(/\s+/).filter(Boolean);
    list = list.filter((a) => matchesSearchQuery(a, rawQ, tokens));
  }

  if (country && country.trim() !== '' && country !== 'Country' && country !== 'All') {
    const c = country.toLowerCase().trim();
    list = list.filter((a) => a.country.toLowerCase() === c || a.countryCode.toLowerCase() === c);
  }

  if (minRank !== undefined && !isNaN(minRank)) {
    list = list.filter((a) => a.ranking >= minRank);
  }

  if (maxRank !== undefined && !isNaN(maxRank)) {
    list = list.filter((a) => a.ranking <= maxRank);
  }

  if (sortBy === 'name') {
    list = [...list].sort((a, b) => a.name.localeCompare(b.name));
  } else if (sortBy === 'points') {
    list = [...list].sort(
      (a, b) =>
        (b.winRate ?? -1) - (a.winRate ?? -1) || pointsValue(b.points) - pointsValue(a.points) || a.ranking - b.ranking
    );
  } else {
    // Rank sort: ranked players first, then name
    list = [...list].sort((a, b) => a.ranking - b.ranking);
  }

  const total = list.length;
  const totalPages = Math.ceil(total / pageSize);
  const startIndex = (page - 1) * pageSize;
  const items = list.slice(startIndex, startIndex + pageSize);

  return {
    items,
    total,
    page,
    pageSize,
    totalPages,
  };
}

export async function searchAllAthletes(
  query: string,
  limit: number = 8
): Promise<UnifiedAthlete[]> {
  const rawQ = query.toLowerCase().trim();
  if (!rawQ) return [];

  const sports = ['Tennis', 'Table Tennis', 'Football', 'Basketball'] as const;
  const allAthletesPromises = sports.map((s) => getAthletesBySport(s));
  const resultsBySport = await Promise.all(allAthletesPromises);
  const allAthletes = resultsBySport.flat();

  const tokens = rawQ.split(/\s+/).filter(Boolean);
  const matched = allAthletes.filter((a) => matchesSearchQuery(a, rawQ, tokens));

  // Relevance ranking: exact/prefix name matches first, then rank
  matched.sort((a, b) => {
    const aName = a.name.toLowerCase();
    const bName = b.name.toLowerCase();

    const aExact = aName === rawQ;
    const bExact = bName === rawQ;
    if (aExact && !bExact) return -1;
    if (!aExact && bExact) return 1;

    const aStartsWith = aName.startsWith(rawQ);
    const bStartsWith = bName.startsWith(rawQ);
    if (aStartsWith && !bStartsWith) return -1;
    if (!aStartsWith && bStartsWith) return 1;

    return a.ranking - b.ranking;
  });

  return matched.slice(0, limit);
}


const MERGED_ID_MAP: Record<string, string> = {
  '14451': '54',    // Benedikt DUDA (merged into primary ID 54)
  '2896': '3341',   // Lee Daeun (merged into primary ID 3341)
};

export async function getAthleteById(
  id: string,
  sport: 'Tennis' | 'Table Tennis' | 'Football' | 'Basketball' = 'Tennis'
): Promise<UnifiedAthlete | null> {
  let targetId = String(id);
  let cleanId = targetId.replace(/^(b_nat_|b_club_|nat_|club_)/, '');

  if (MERGED_ID_MAP[cleanId]) {
    cleanId = MERGED_ID_MAP[cleanId];
    targetId = cleanId;
  } else if (MERGED_ID_MAP[targetId]) {
    targetId = MERGED_ID_MAP[targetId];
    cleanId = targetId;
  }

  const matchesId = (a: UnifiedAthlete) =>
    String(a.id) === targetId ||
    String(a.extraInfo?.id) === targetId ||
    String(a.id) === cleanId ||
    String(a.extraInfo?.id) === cleanId;
  const isClubId = /^(b_club_|club_)/.test(targetId);

  // 1. Basketball club IDs carry a prefix; resolve them against the clubs file
  //    before the bare number can match an unrelated national team.
  if (isClubId) {
    const clubs = await getJsonData<BasketballClub[]>('basketball_clubs.json');
    const club = clubs.find((c) => String(c.id) === cleanId);
    if (club) return toUnifiedAthlete({ ...club, id: `b_club_${club.id}` }, 'Basketball');
  }

  // 2. Resolve within the requested sport. IDs are only unique per sport
  //    (e.g. 7 is both a tennis player and a football team), so the lookup map is
  //    keyed by sport and other sports are only scanned as a last resort below.
  const list = await getAthletesBySport(sport);
  if (athleteIdMap[`${sport}_${targetId}`]) return athleteIdMap[`${sport}_${targetId}`];
  if (athleteIdMap[`${sport}_${cleanId}`]) return athleteIdMap[`${sport}_${cleanId}`];
  const athlete = list.find(matchesId);
  if (athlete) return athlete;

  // 3. Un-prefixed basketball club IDs
  if (sport === 'Basketball' && !isClubId) {
    const clubs = await getJsonData<BasketballClub[]>('basketball_clubs.json');
    const club = clubs.find((c) => String(c.id) === cleanId);
    if (club) return toUnifiedAthlete({ ...club, id: `b_club_${club.id}` }, 'Basketball');
  }

  // 4. Last resort for links without a (correct) sport: other sports
  for (const s of ['Tennis', 'Table Tennis', 'Football', 'Basketball'] as const) {
    if (s === sport) continue;
    const found = (await getAthletesBySport(s)).find(matchesId);
    if (found) return found;
  }

  return null;
}

export async function getAthleteHistory(
  id: string,
  sport: 'Tennis' | 'Table Tennis' | 'Football' | 'Basketball' = 'Tennis'
): Promise<HistoryPoint[]> {
  let primaryFilename = 'player_histories.json';
  if (sport === 'Table Tennis') primaryFilename = 'tt_player_histories.json';
  else if (sport === 'Football') primaryFilename = 'football_team_histories.json';
  else if (sport === 'Basketball') primaryFilename = 'basketball_team_histories.json';

  let cleanId = String(id).replace(/^(b_nat_|b_club_|nat_|club_)/, '');
  if (MERGED_ID_MAP[cleanId]) cleanId = MERGED_ID_MAP[cleanId];
  if (MERGED_ID_MAP[String(id)]) cleanId = MERGED_ID_MAP[String(id)];

  if (!historyFileCache[primaryFilename]) {
    historyFileCache[primaryFilename] = await getJsonData<Record<string, HistoryPoint[]>>(primaryFilename);
  }
  const primaryDict = historyFileCache[primaryFilename];
  if (primaryDict) {
    if (primaryDict[String(id)]) return primaryDict[String(id)];
    if (primaryDict[cleanId]) return primaryDict[cleanId];
  }

  // Fallback to checking other history files if not found
  for (const f of [
    'player_histories.json',
    'tt_player_histories.json',
    'football_team_histories.json',
    'basketball_team_histories.json',
  ]) {
    if (f === primaryFilename) continue;
    if (!historyFileCache[f]) {
      historyFileCache[f] = await getJsonData<Record<string, HistoryPoint[]>>(f);
    }
    const dict = historyFileCache[f];
    if (dict) {
      if (dict[String(id)]) return dict[String(id)];
      if (dict[cleanId]) return dict[cleanId];
    }
  }

  return [];
}

export async function getUniqueCountries(
  sport: 'Tennis' | 'Table Tennis' | 'Football' | 'Basketball' = 'Tennis'
): Promise<string[]> {
  const athletes = await getAthletesBySport(sport);
  const countrySet = new Set<string>();
  athletes.forEach((a) => {
    if (a.country && a.country !== 'Unknown') countrySet.add(a.country);
  });
  return Array.from(countrySet).sort();
}

function isCollegeBasketballData(data: unknown): data is CollegeBasketballData {
  return !!data && typeof data === 'object' && !Array.isArray(data) && 'leagues' in data;
}

function errorDetail(body: unknown, status: number): string {
  if (body && typeof body === 'object' && 'detail' in body) return String(body.detail);
  return `HTTP ${status}`;
}

async function getCollegeBasketballFromApi(): Promise<CollegeBasketballData | null> {
  try {
    const res = await fetch(`${API_BASE_URL}/college-basketball`, { signal: AbortSignal.timeout(10_000) });
    if (!res.ok) return null;
    const data: unknown = await res.json();
    return isCollegeBasketballData(data) ? data : null;
  } catch {
    return null; // backend unreachable or slow: the bundled snapshot still works
  }
}

const snapshotTime = (data: CollegeBasketballData | null) => (data ? Date.parse(data.generated_at) || 0 : 0);

/**
 * Odds live in two places: the snapshot bundled with the site (refreshed by the daily
 * GitHub job) and the backend (refreshed by the admin "Fetch latest odds" button).
 * Show whichever is newer.
 */
export async function getCollegeBasketball(): Promise<CollegeBasketballData | null> {
  const [bundled, live] = await Promise.all([
    getJsonData<CollegeBasketballData>('college_basketball.json').then((d) => (isCollegeBasketballData(d) ? d : null)),
    typeof window === 'undefined' ? Promise.resolve(null) : getCollegeBasketballFromApi(),
  ]);
  return snapshotTime(live) > snapshotTime(bundled) ? live : bundled;
}

export class AdminAuthError extends Error {
  name = 'AdminAuthError';
}

export type OddsSport = 'college-basketball' | 'nba' | 'nfl' | 'tennis';

/** Live Kalshi prices for the games on a sport's odds board (read through the backend: Kalshi blocks browsers). */
export async function getKalshiPrices(sport: OddsSport): Promise<KalshiPrices | null> {
  if (typeof window === 'undefined') return null;
  try {
    const res = await fetch(`${API_BASE_URL}/odds/${sport}/kalshi`, { signal: AbortSignal.timeout(30_000) });
    if (!res.ok) return null;
    const data = (await res.json()) as KalshiPrices;
    return data && typeof data.leagues === 'object' ? data : null;
  } catch {
    return null;
  }
}

/** One game's Kalshi price history and player props; null when Kalshi doesn't list it. */
export async function getKalshiGameDetail(sport: OddsSport, gameId: string): Promise<KalshiGameDetail | null> {
  try {
    const res = await fetch(`${API_BASE_URL}/odds/${sport}/kalshi/${encodeURIComponent(gameId)}`, {
      signal: AbortSignal.timeout(30_000),
    });
    return res.ok ? ((await res.json()) as KalshiGameDetail) : null;
  } catch {
    return null;
  }
}

/**
 * Players for the Kalshi tennis page only: our tennis players, then the ones only Kalshi lists, both with recent
 * ITF form. Returns copies, so none of this reaches Compare, search, rankings or player details.
 */
export async function getKalshiTennisAthletes(): Promise<UnifiedAthlete[]> {
  const [ours, kalshi] = await Promise.all([
    getAthletesBySport('Tennis'),
    getJsonData<Partial<KalshiTennisPlayersFile>>('kalshi_tennis_players.json'),
  ]);
  const kalshiOnly = (kalshi.players ?? []).map((raw) => ({
    ...toUnifiedAthlete(raw, 'Tennis'),
    // Drop the default style and estimated points: these players are unranked.
    playingStyle: raw.playing_style,
    points: undefined,
  }));
  return [...ours, ...kalshiOnly].map((athlete) => {
    const form = kalshi.form?.[athlete.id];
    return form
      ? { ...athlete, recentForm: { wins: form[0], losses: form[1], days: kalshi.form_days ?? 90, last5: form[2] } }
      : athlete;
  });
}

/**
 * Kalshi tennis: open matches and tournament-winner markets, or the matches finished in the last days.
 * 'saved' is the last open board the backend loaded: quick, but its prices can be hours old (see fetched_at).
 */
export async function getKalshiTennis(part: 'open' | 'finished' | 'saved'): Promise<KalshiTennisBoard | null> {
  if (typeof window === 'undefined') return null;
  try {
    const res = await fetch(`${API_BASE_URL}/kalshi/tennis${part === 'saved' ? '/saved' : `?part=${part}`}`, { signal: AbortSignal.timeout(30_000) });
    if (!res.ok) return null;
    const data = (await res.json()) as KalshiTennisBoard;
    return Array.isArray(data?.tours) ? data : null;
  } catch {
    return null;
  }
}

/** NBA / NFL / tennis odds (same shape as college). Backend only: no bundled snapshot. */
export async function getProOdds(sport: Exclude<OddsSport, 'college-basketball'>): Promise<CollegeBasketballData | null> {
  if (typeof window === 'undefined') return null;
  try {
    const res = await fetch(`${API_BASE_URL}/odds/${sport}`, { signal: AbortSignal.timeout(10_000) });
    if (!res.ok) return null;
    const data: unknown = await res.json();
    return isCollegeBasketballData(data) ? data : null;
  } catch {
    return null;
  }
}

/** Admin only: pull fresh odds for one sport now. Each pull spends Odds API credits. */
export async function refreshOdds(sport: OddsSport, adminKey: string): Promise<CollegeBasketballData> {
  const path = sport === 'college-basketball' ? '/college-basketball/refresh' : `/odds/${sport}/refresh`;
  const res = await fetch(`${API_BASE_URL}${path}`, {
    method: 'POST',
    headers: { 'X-Admin-Key': adminKey },
    signal: AbortSignal.timeout(60_000),
  });
  const body: unknown = await res.json().catch(() => null);
  if (res.status === 401) throw new AdminAuthError('Wrong admin password');
  if (!res.ok || !isCollegeBasketballData(body)) {
    throw new Error(`Could not fetch odds: ${errorDetail(body, res.status)}`);
  }
  return body;
}
