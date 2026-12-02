/** Client for the backend's admin-only analytics endpoints (/analytics/admin/*). */
import { API_BASE_URL } from '@/lib/api';

export class AdminAuthError extends Error {
  name = 'AdminAuthError';
}

export type EventType = 'pageview' | 'click' | 'engagement' | 'custom';

export interface Summary {
  visitors: number;
  new_visitors: number;
  returning_visitors: number;
  sessions: number;
  pageviews: number;
  clicks: number;
  bounce_rate: number;
  avg_engaged_seconds: number;
  pages_per_session: number;
}

export interface TimePoint {
  bucket: string; // local time, 'YYYY-MM-DDTHH:00'
  visitors: number;
  sessions: number;
  pageviews: number;
}

export interface NamedCount {
  name: string;
  visitors: number;
  sessions: number;
}

export interface Overview {
  range: { start: string; end: string; timezone: string; bucket: 'hour' | 'day' };
  summary: Summary;
  previous: Summary;
  live_visitors: number;
  timeseries: TimePoint[];
  pages: { path: string; views: number; visitors: number }[];
  entry_pages: { path: string; visitors: number; sessions: number }[];
  exit_pages: { path: string; visitors: number; sessions: number }[];
  referrers: { source: string; visitors: number; sessions: number }[];
  campaigns: { source: string | null; medium: string | null; campaign: string | null; visitors: number; sessions: number }[];
  countries: { country_code: string | null; country: string; visitors: number; sessions: number }[];
  cities: { city: string; region: string | null; country_code: string | null; visitors: number; sessions: number }[];
  browsers: NamedCount[];
  os: NamedCount[];
  devices: NamedCount[];
  languages: NamedCount[];
  screens: NamedCount[];
  clicks: { tag: string | null; text: string | null; href: string | null; clicks: number; visitors: number; pages: number }[];
}

export interface SessionInfo {
  id: string;
  visitor_id: string;
  started_at: string;
  last_seen_at: string;
  duration_seconds: number;
  engaged_seconds: number;
  ip: string | null;
  location: {
    country: string | null;
    country_code: string | null;
    region: string | null;
    city: string | null;
    latitude: number | null;
    longitude: number | null;
    timezone: string | null;
    isp: string | null;
  };
  device: {
    type: string | null;
    browser: string | null;
    browser_version: string | null;
    os: string | null;
    os_version: string | null;
    brand: string | null;
    model: string | null;
    is_bot: boolean;
    user_agent: string | null;
    screen: string | null;
    viewport: string | null;
    language: string | null;
    timezone: string | null;
  };
  source: {
    referrer: string | null;
    referrer_domain: string | null;
    utm_source: string | null;
    utm_medium: string | null;
    utm_campaign: string | null;
    utm_term: string | null;
    utm_content: string | null;
  };
  landing_path: string | null;
  exit_path: string | null;
  pageviews: number;
  clicks: number;
  events: number;
}

export interface EventInfo {
  id: number;
  session_id: string;
  visitor_id: string;
  type: EventType;
  occurred_at: string;
  path: string;
  query: string | null;
  title: string | null;
  target: { tag: string | null; text: string | null; href: string | null; selector: string | null } | null;
  duration_ms: number | null;
  data: {
    x?: number;
    y?: number;
    viewport_width?: number;
    element_id?: string;
    label?: string;
    outbound?: boolean;
    scroll_depth?: number;
    name?: string;
    props?: Record<string, unknown>;
  };
  visitor?: {
    ip: string | null;
    city: string | null;
    region: string | null;
    country: string | null;
    country_code: string | null;
    browser: string | null;
    os: string | null;
    device_type: string | null;
  };
}

export interface Page<T> {
  total: number;
  items: T[];
}

export interface SessionDetail {
  session: SessionInfo;
  events: EventInfo[];
  visitor: {
    visit_count: number;
    first_seen_at: string | null;
    recent_visits: {
      id: string;
      started_at: string;
      pageviews: number;
      landing_path: string | null;
      city: string | null;
      country_code: string | null;
    }[];
  };
}

type Params = Record<string, string | number | boolean | null | undefined>;

async function get<T>(adminKey: string, path: string, params: Params = {}, signal?: AbortSignal): Promise<T> {
  const query = new URLSearchParams();
  for (const [key, value] of Object.entries(params)) {
    if (value !== undefined && value !== null && value !== '') query.set(key, String(value));
  }
  const qs = query.toString();
  const res = await fetch(`${API_BASE_URL}/analytics/admin${path}${qs ? `?${qs}` : ''}`, {
    headers: { 'X-Admin-Key': adminKey },
    cache: 'no-store',
    signal,
  });
  if (res.status === 401) throw new AdminAuthError('Wrong admin password');
  if (!res.ok) {
    let detail = '';
    try {
      detail = (await res.json())?.detail ?? '';
    } catch {
      // not JSON
    }
    throw new Error(detail ? `${detail} (HTTP ${res.status})` : `Request failed (HTTP ${res.status})`);
  }
  return res.json() as Promise<T>;
}

export function browserTimezone(): string {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
  } catch {
    return 'UTC';
  }
}

export const adminApi = {
  overview: (key: string, days: number, signal?: AbortSignal) =>
    get<Overview>(key, '/overview', { days, tz: browserTimezone() }, signal),
  sessions: (key: string, params: { days: number; q?: string; live?: boolean; limit?: number; offset?: number }, signal?: AbortSignal) =>
    get<Page<SessionInfo>>(key, '/sessions', params, signal),
  session: (key: string, id: string, signal?: AbortSignal) =>
    get<SessionDetail>(key, `/sessions/${encodeURIComponent(id)}`, {}, signal),
  events: (key: string, params: { days: number; type?: EventType; q?: string; path?: string; limit?: number; offset?: number }, signal?: AbortSignal) =>
    get<Page<EventInfo>>(key, '/events', params, signal),
};
