export interface SportCard {
  id: string;
  title: string;
  subtitle: string;
  image: string;
  iconName: 'tennis' | 'table-tennis' | 'football' | 'basketball';
  gradientOverlay: string;
  arrowBg: string;
}

// Data models for Local Cached Dataset

export interface HistoryPoint {
  date: string;
  ranking: number;
}

export interface TennisPlayer {
  id: number | string;
  name: string;
  country: string;
  ranking: number;
  highest_ranking?: number;
  highest_ranking_date?: string;
  career_high_rank?: number;
  career_high_date?: string;
  birth_date?: string;
  height?: number | string;
  weight?: number | string;
  playing_style?: string;
  wins?: number;
  losses?: number;
  image_url?: string;
  gender?: 'Men' | 'Women' | string;
  source?: string;
  last_updated?: string;
  titles?: number;
  turned_pro?: number | string;
  prize_money?: string;
  external_id?: string;
  slug?: string;
}

export interface TableTennisPlayer {
  id: number | string;
  name: string;
  country: string;
  ranking: number;
  career_high_rank?: number;
  birth_date?: string;
  weight?: number | string;
  playing_style?: string;
  win_percentage?: number;
  image_url?: string;
  source?: string;
  gender?: 'Men' | 'Women' | string;
  last_updated?: string;
}

export interface FootballTeam {
  id: number | string;
  name: string;
  country: string;
  confederation?: string;
  founded_year?: number;
  stadium?: string;
  manager?: string;
  nickname?: string;
  image_url?: string;
  website?: string;
  description?: string;
  ranking: number;
  category?: string;
  total_trophies?: number;
  world_cup_titles?: number;
  captain?: string;
  main_rivals?: string;
  honors_json?: string;
  last_updated?: string;
  ranking_history?: string;
  highest_ranking?: number;
  highest_ranking_date?: string;
  career_high_rank?: number;
  career_high_date?: string;
}

export interface BasketballClub {
  id: number | string;
  name: string;
  city?: string;
  country: string;
  league?: string;
  conference?: string;
  founded_year?: number;
  arena?: string;
  capacity?: number;
  head_coach?: string;
  nickname?: string;
  image_url?: string;
  website?: string;
  description?: string;
  ranking: number;
  category?: string;
  titles?: number;
  playoff_appearances?: number;
  market_value?: string;
  current_season_record?: string;
  star_player?: string;
  owner?: string;
  general_manager?: string;
  honors_json?: string;
  last_updated?: string;
}

export interface UnifiedAthlete {
  id: string;
  sport: 'Tennis' | 'Table Tennis' | 'Football' | 'Basketball';
  name: string;
  country: string;
  countryCode: string;
  ranking: number;
  careerHighRank?: number;
  careerHighDate?: string;
  gender?: string;
  age?: number;
  birthDate?: string;
  playingStyle?: string;
  winRate?: number;
  wins?: number;
  losses?: number;
  imageUrl?: string;
  points?: string;
  /** Tennis: ITF singles results on Kalshi over the last `days` days. */
  recentForm?: { wins: number; losses: number; days: number; /** 'WLWWL', newest first. */ last5: string };
  /** The raw source record (sport-specific fields). */
  extraInfo?: Record<string, unknown>;
}

// College basketball betting data (scraper/college_basketball_odds.py -> college_basketball.json)

export interface CbbTeam {
  id: string;
  name: string;
  short_name: string;
  location: string;
  mascot: string;
  abbreviation: string;
  conference: string;
  logo: string | null;
  wins: number;
  losses: number;
  win_pct: number | null;
  record: string | null;
  home_record: string | null;
  away_record: string | null;
  conference_record: string | null;
  vs_ap_top25: string | null;
  streak: string | null;
  ppg: number | null;
  opp_ppg: number | null;
  point_diff: number | null;
  /** Tennis players only: ESPN singles ranking and points. */
  rank?: number | null;
  points?: number | null;
}

export interface CbbGameSide {
  name: string;
  team_id: string | null;
  short_name?: string;
  logo?: string | null;
  conference?: string;
  record?: string | null;
  venue_record?: string | null;
  conference_record?: string | null;
  streak?: string | null;
  ppg?: number | null;
  opp_ppg?: number | null;
  /** Tennis: ESPN singles ranking and points. */
  rank?: number | null;
  points?: number | null;
}

export interface CbbPrice {
  point: number | null;
  price: number;
}

export interface CbbBookLine {
  key: string;
  title: string;
  last_update: string | null;
  moneyline?: { home: number; away: number };
  spread?: { home: CbbPrice; away: CbbPrice };
  total?: { over: CbbPrice; under: CbbPrice };
}

export interface CbbGame {
  id: string;
  commence_time: string;
  /** Odds API sport title, e.g. "ATP Australian Open" (tennis cards show it). */
  tournament?: string | null;
  home: CbbGameSide;
  away: CbbGameSide;
  best_moneyline: {
    home: { price: number; book: string } | null;
    away: { price: number; book: string } | null;
  };
  fair_win_prob: { home: number; away: number } | null;
  consensus_spread: { home: number; away: number } | null;
  consensus_total: number | null;
  books: CbbBookLine[];
}

export interface CbbLeague {
  title: string;
  season: string | null;
  odds_sport_key: string;
  records_updated_at: string;
  odds_updated_at: string | null;
  odds_status: 'ok' | 'inactive' | 'not_fetched';
  games: CbbGame[];
  unmatched_teams: string[];
  teams: CbbTeam[];
}

/** One side of a Kalshi game-winner market. Prices are dollars per $1 contract, i.e. probabilities. */
export interface KalshiSide {
  name: string | null;
  ticker?: string | null;
  bid: number | null;
  ask: number | null;
  last: number | null;
  /** Live price; null once the market has closed. */
  prob: number | null;
}

export interface KalshiGame {
  event: string;
  code: string;
  url: string;
  status: 'open' | 'final';
  winner: 'home' | 'away' | null;
  home: KalshiSide;
  away: KalshiSide;
  /** Price in the hour before tip-off (started and finished games). */
  pregame?: { home: number; away: number } | null;
  /** [side, line, probability that side wins by more than line]. */
  spread?: ['home' | 'away', number, number][];
  /** [line, probability of more than line total points]. */
  total?: [number, number][];
  /** Number of player-prop markets (details from the per-game endpoint). */
  props: number;
  futures?: { label: string; home?: number | null; away?: number | null } | null;
}

/** GET /odds/{sport}/kalshi/{game_id}: home win probability over time, and player props. */
export interface KalshiGameDetail {
  tipoff: number;
  history: [number, number][];
  live: [number, number][];
  props: { category: string; players: { name: string; lines: [string, number | null, number][] }[] }[];
}

export interface KalshiTennisPlayer {
  name: string;
  prob: number | null;
  ask: number | null;
  /** From the ESPN ATP / WTA top 150, when the player is in it. */
  rank?: number;
  points?: number;
  country?: string;
  flag?: string;
}

export interface KalshiTennisMatch {
  event: string;
  url: string;
  tournament: string;
  start: string;
  state: 'upcoming' | 'live' | 'final';
  /** Index into players of the winner, once settled. */
  winner: 0 | 1 | null;
  /** Sides in the order of players; null before the first game or when Kalshi has no scoring for the match. */
  score?: {
    sets: [number, number][];
    /** Tiebreak points per set, null for sets without one. */
    tiebreaks: ([number, number] | null)[];
    /** Points in the current game ('0', '15', '40', 'AD'); null once the match is over. */
    game: [string, string] | null;
    server: 0 | 1 | null;
    /** How it ended when not played out, e.g. 'retired'. */
    note: string | null;
  } | null;
  players: KalshiTennisPlayer[];
}

/** GET /kalshi/tennis: every open or recently finished Kalshi tennis match, and tournament-winner markets. */
export interface KalshiTennisBoard {
  fetched_at: string;
  tours: { key: string; label: string; matches: KalshiTennisMatch[] }[];
  futures: {
    event: string;
    tour: 'atp' | 'wta';
    title: string;
    subtitle?: string | null;
    close?: string | null;
    url: string;
    players: { name: string; prob: number }[];
  }[];
}

/** kalshi_tennis_players.json (scripts/fetch_kalshi_tennis_players.py): players Kalshi lists that players.json lacks. */
export interface KalshiTennisPlayersFile {
  generated_at: string;
  form_days: number;
  players: {
    id: string;
    name: string;
    country: string;
    gender: 'M' | 'F';
    source: 'Kalshi';
    /** From ESPN / Wikidata, when they have the player. */
    birth_date?: string;
    height?: string;
    playing_style?: string;
    image_url?: string;
  }[];
  /** [wins, losses, last five newest first] by player id, for players.json ids too. */
  form: Record<string, [number, number, string]>;
}

/** GET /odds/{sport}/kalshi: Kalshi prices keyed by league, then odds-board game id. */
export interface KalshiPrices {
  fetched_at: string | null;
  leagues: Record<string, Record<string, KalshiGame>>;
}

export interface CollegeBasketballData {
  generated_at: string;
  odds_pulled_at?: string;
  sources: { odds: string; records: string };
  regions: string;
  markets: string[];
  leagues: { men?: CbbLeague; women?: CbbLeague; nba?: CbbLeague; nfl?: CbbLeague; atp?: CbbLeague; wta?: CbbLeague };
  odds_api_credits?: { remaining: number | null; used: number | null };
}
