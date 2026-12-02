/**
 * Website analytics tracker. Started once from src/instrumentation-client.ts.
 *
 * Records page views, every click, time spent on each page (visible time only) and how
 * far it was scrolled, and sends them in small batches to the backend's
 * POST /analytics/collect, which adds the IP address, location and device.
 *
 * - visitor id: random, kept in localStorage (identifies a returning browser, not a person)
 * - session id: random, rotated after 30 minutes without activity
 * - nothing typed into form fields is ever recorded
 * - /admin pages are not tracked, and a browser can opt out (the admin page offers it)
 */
import { API_BASE_URL } from '@/lib/api';

const ENDPOINT = `${API_BASE_URL}/analytics/collect`;
const BASE_PATH = (process.env.NEXT_PUBLIC_BASE_PATH || '').replace(/\/+$/, '');

const VISITOR_KEY = 'ss_analytics_visitor';
const SESSION_KEY = 'ss_analytics_session';
export const OPT_OUT_KEY = 'ss_analytics_opt_out';

const SESSION_TIMEOUT_MS = 30 * 60 * 1000;
const FLUSH_DELAY_MS = 4000;
const MAX_QUEUE = 20;
const MIN_ENGAGEMENT_MS = 500;

const CLICKABLE =
  'a,button,input,select,textarea,label,summary,[role="button"],[role="link"],[role="tab"],[role="menuitem"],[role="option"],[role="switch"],[role="checkbox"],[data-track]';

type EventType = 'pageview' | 'click' | 'engagement' | 'custom';

interface ClickTarget {
  tag: string;
  text?: string;
  href?: string;
  selector?: string;
  id?: string;
  label?: string;
  x?: number;
  y?: number;
  viewport_width?: number;
  outbound?: boolean;
}

interface QueuedEvent {
  type: EventType;
  ts: number;
  path: string;
  query?: string;
  title?: string;
  target?: ClickTarget;
  duration_ms?: number;
  scroll_depth?: number;
  name?: string;
  props?: Record<string, unknown>;
}

interface SessionContext {
  language?: string;
  timezone?: string;
  screen?: string;
  viewport?: string;
  referrer?: string;
  utm_source?: string;
  utm_medium?: string;
  utm_campaign?: string;
  utm_term?: string;
  utm_content?: string;
}

interface StoredSession {
  id: string;
  lastActivity: number;
  context: SessionContext;
}

interface CurrentPage {
  key: string;
  path: string;
  visibleSince: number | null;
  activeMs: number;
  maxScroll: number;
}

let started = false;
let memoryVisitorId: string | null = null;
let memorySession: StoredSession | null = null;
let queue: QueuedEvent[] = [];
let queueSession: StoredSession | null = null;
let flushTimer: ReturnType<typeof setTimeout> | null = null;
let page: CurrentPage | null = null;
let firstSessionOfPageLoad = true;

// ----------------------------------------------------------------------------- storage

function readStorage(storage: 'localStorage' | 'sessionStorage', key: string): string | null {
  try {
    return window[storage].getItem(key);
  } catch {
    return null;
  }
}

function writeStorage(key: string, value: string): void {
  try {
    window.localStorage.setItem(key, value);
  } catch {
    // Private mode / blocked storage: ids then live for this page load only.
  }
}

function randomId(): string {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') return crypto.randomUUID();
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
}

export function isOptedOut(): boolean {
  return readStorage('localStorage', OPT_OUT_KEY) === '1';
}

export function setOptOut(optOut: boolean): void {
  try {
    if (optOut) window.localStorage.setItem(OPT_OUT_KEY, '1');
    else window.localStorage.removeItem(OPT_OUT_KEY);
  } catch {
    // ignore
  }
}

function visitorId(): string {
  const stored = readStorage('localStorage', VISITOR_KEY);
  if (stored) return stored;
  const id = memoryVisitorId ?? randomId();
  memoryVisitorId = id;
  writeStorage(VISITOR_KEY, id);
  return id;
}

// ----------------------------------------------------------------------------- session

function externalReferrer(): string | undefined {
  const ref = document.referrer;
  if (!ref) return undefined;
  try {
    return new URL(ref).host === window.location.host ? undefined : ref;
  } catch {
    return undefined;
  }
}

function sessionContext(): SessionContext {
  const params = new URLSearchParams(window.location.search);
  const utm = (name: string) => params.get(`utm_${name}`) || undefined;
  return {
    language: navigator.language,
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    screen: `${window.screen.width}x${window.screen.height}`,
    viewport: `${window.innerWidth}x${window.innerHeight}`,
    // A session that starts mid-visit (after 30 idle minutes) didn't come from the referrer.
    referrer: firstSessionOfPageLoad ? externalReferrer() : undefined,
    utm_source: utm('source'),
    utm_medium: utm('medium'),
    utm_campaign: utm('campaign'),
    utm_term: utm('term'),
    utm_content: utm('content'),
  };
}

/** The current session, rotated after 30 idle minutes. Shared across tabs via localStorage. */
function touchSession(now: number): StoredSession {
  let session = memorySession;
  const raw = readStorage('localStorage', SESSION_KEY);
  if (raw) {
    try {
      const parsed = JSON.parse(raw) as StoredSession;
      if (parsed && typeof parsed.id === 'string' && typeof parsed.lastActivity === 'number') session = parsed;
    } catch {
      // corrupted value: start a new session
    }
  }
  if (!session || now - session.lastActivity > SESSION_TIMEOUT_MS) {
    session = { id: randomId(), lastActivity: now, context: sessionContext() };
    firstSessionOfPageLoad = false;
  }
  session.lastActivity = now;
  memorySession = session;
  writeStorage(SESSION_KEY, JSON.stringify(session));
  return session;
}

// ----------------------------------------------------------------------------- sending

function send(session: StoredSession, events: QueuedEvent[], useBeacon: boolean): void {
  const body = JSON.stringify({
    visitor_id: visitorId(),
    session_id: session.id,
    sent_at: Date.now(),
    context: session.context,
    events,
  });
  // text/plain keeps this a "simple" CORS request: no preflight, and sendBeacon allows it.
  if (useBeacon && typeof navigator.sendBeacon === 'function') {
    if (navigator.sendBeacon(ENDPOINT, new Blob([body], { type: 'text/plain;charset=UTF-8' }))) return;
  }
  fetch(ENDPOINT, {
    method: 'POST',
    body,
    headers: { 'Content-Type': 'text/plain;charset=UTF-8' },
    keepalive: true,
    credentials: 'omit',
  }).catch(() => {
    // Analytics must never break the site; a lost batch is acceptable.
  });
}

function flush(useBeacon = false): void {
  if (flushTimer) {
    clearTimeout(flushTimer);
    flushTimer = null;
  }
  if (!queue.length || !queueSession) return;
  const events = queue;
  queue = [];
  for (let i = 0; i < events.length; i += MAX_QUEUE) {
    send(queueSession, events.slice(i, i + MAX_QUEUE), useBeacon);
  }
}

function scheduleFlush(delay: number): void {
  if (flushTimer) {
    if (delay > 0) return;
    clearTimeout(flushTimer);
  }
  flushTimer = setTimeout(() => flush(false), delay);
}

function enqueue(event: Omit<QueuedEvent, 'ts'>, flushDelay = FLUSH_DELAY_MS): void {
  if (isOptedOut()) return;
  const now = Date.now();
  const session = touchSession(now);
  if (queueSession && queueSession.id !== session.id) flush(false);
  queueSession = session;
  queue.push({ ...event, ts: now });
  if (queue.length >= MAX_QUEUE) flush(false);
  else scheduleFlush(flushDelay);
}

// ----------------------------------------------------------------------------- pages

function currentPath(): string {
  let path = window.location.pathname;
  if (BASE_PATH && path.startsWith(BASE_PATH)) path = path.slice(BASE_PATH.length);
  return path || '/';
}

function isTrackedPath(path: string): boolean {
  return !/^\/admin(\/|$)/.test(path);
}

function pageKey(): string {
  return `${window.location.pathname}${window.location.search}`;
}

function finishPage(useBeacon: boolean): void {
  if (!page) return;
  const now = Date.now();
  if (page.visibleSince !== null) {
    page.activeMs += now - page.visibleSince;
    page.visibleSince = document.visibilityState === 'visible' ? now : null;
  }
  if (page.activeMs >= MIN_ENGAGEMENT_MS && isTrackedPath(page.path)) {
    enqueue({ type: 'engagement', path: page.path, duration_ms: Math.round(page.activeMs), scroll_depth: page.maxScroll });
  }
  page.activeMs = 0;
  if (useBeacon) flush(true);
}

function startPage(): void {
  const key = pageKey();
  if (page && page.key === key) return;
  if (page) finishPage(false);

  const path = currentPath();
  page = {
    key,
    path,
    visibleSince: document.visibilityState === 'visible' ? Date.now() : null,
    activeMs: 0,
    maxScroll: 0,
  };
  if (!isTrackedPath(path)) return;

  const query = window.location.search || undefined;
  // Let the new page render first so its title is the one recorded.
  setTimeout(() => {
    enqueue({ type: 'pageview', path, query, title: document.title || undefined }, 0);
  }, 50);
  // Starting scroll depth, once the page's content has had a moment to load.
  setTimeout(() => {
    if (page && page.key === key) page.maxScroll = Math.max(page.maxScroll, visibleDepth());
  }, 1000);
}

// ----------------------------------------------------------------------------- clicks

function cleanText(text: string | null | undefined, max = 200): string | undefined {
  const value = (text || '').replace(/\s+/g, ' ').trim();
  return value ? value.slice(0, max) : undefined;
}

function selectorFor(el: Element): string {
  const parts: string[] = [];
  let node: Element | null = el;
  for (let depth = 0; node && node !== document.body && depth < 4; depth++) {
    const tag = node.tagName.toLowerCase();
    if (node.id) {
      parts.unshift(`${tag}#${node.id}`);
      break;
    }
    const parent: Element | null = node.parentElement;
    const siblings = parent ? Array.from(parent.children).filter((c) => c.tagName === node!.tagName) : [];
    parts.unshift(siblings.length > 1 ? `${tag}:nth-of-type(${siblings.indexOf(node) + 1})` : tag);
    node = parent;
  }
  return parts.join(' > ');
}

function describeTarget(el: Element): Pick<ClickTarget, 'tag' | 'text' | 'href' | 'label' | 'outbound'> {
  const tag = el.tagName.toLowerCase();
  const label = cleanText(el.getAttribute('aria-label') || el.getAttribute('title'));
  const track = cleanText(el.getAttribute('data-track'));

  // Never record what someone typed: only describe the field.
  if (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement || el instanceof HTMLSelectElement) {
    const kind = el instanceof HTMLInputElement ? el.type : tag;
    const name = track || label || cleanText(el.getAttribute('placeholder')) || cleanText(el.getAttribute('name'));
    return { tag, text: name ? `${kind}: ${name}` : kind, label };
  }

  // textContent (not innerText) avoids forcing a layout when a big container is clicked.
  let text = track || label || cleanText(el.textContent);
  if (!text) {
    const img = el.querySelector('img[alt]');
    text = cleanText(img?.getAttribute('alt')) || undefined;
  }

  let href: string | undefined;
  let outbound: boolean | undefined;
  const link = el.closest('a[href]') as HTMLAnchorElement | null;
  if (link) {
    try {
      const url = new URL(link.href, window.location.href);
      outbound = url.host !== window.location.host;
      if (outbound) {
        href = url.href;
      } else {
        let path = url.pathname;
        if (BASE_PATH && path.startsWith(BASE_PATH)) path = path.slice(BASE_PATH.length) || '/';
        href = `${path}${url.search}${url.hash}`;
      }
    } catch {
      href = link.getAttribute('href') || undefined;
    }
  }
  return { tag, text, href, label, outbound };
}

function onClick(event: MouseEvent): void {
  const path = currentPath();
  if (!isTrackedPath(path) || !(event.target instanceof Element)) return;
  const el = event.target.closest(CLICKABLE) ?? event.target;
  enqueue({
    type: 'click',
    path,
    target: {
      ...describeTarget(el),
      selector: selectorFor(el).slice(0, 256),
      id: el.id || undefined,
      x: Math.max(0, Math.round(event.clientX)),
      y: Math.max(0, Math.round(event.clientY)),
      viewport_width: window.innerWidth,
    },
  });
}

// ----------------------------------------------------------------------------- scroll

/** How much of the page is in view right now, in % (a page that fits the screen is 100%). */
function visibleDepth(): number {
  // On larger screens the app scrolls inside <main>; otherwise the window scrolls.
  const main = document.querySelector('main');
  const ratio =
    main && main.scrollHeight > main.clientHeight + 1
      ? (main.scrollTop + main.clientHeight) / main.scrollHeight
      : (window.scrollY + window.innerHeight) / Math.max(document.documentElement.scrollHeight, 1);
  return Math.min(100, Math.round(ratio * 100));
}

function onScroll(event: Event): void {
  if (!page) return;
  const target = event.target;
  let depth: number;
  if (target === document || target === document.documentElement || target === document.body) {
    const doc = document.documentElement;
    depth = (window.scrollY + window.innerHeight) / Math.max(doc.scrollHeight, 1);
  } else if (target instanceof HTMLElement && target.clientHeight >= window.innerHeight * 0.5) {
    // The app scrolls inside <main> on larger screens; ignore small inner scrollers.
    depth = (target.scrollTop + target.clientHeight) / Math.max(target.scrollHeight, 1);
  } else {
    return;
  }
  page.maxScroll = Math.max(page.maxScroll, Math.min(100, Math.round(depth * 100)));
}

// ----------------------------------------------------------------------------- public API

/** Record a custom event, e.g. track('odds_refresh', { league: 'ncaam' }). */
export function track(name: string, props?: Record<string, unknown>): void {
  if (!started) return;
  const path = currentPath();
  if (!isTrackedPath(path)) return;
  enqueue({ type: 'custom', path, name, props });
}

function analyticsEnabled(): boolean {
  if (process.env.NEXT_PUBLIC_ANALYTICS === 'off') return false;
  // `npm run dev` only tracks when pointed at a specific backend, so local
  // development doesn't add visits to the production statistics.
  return process.env.NODE_ENV === 'production' || Boolean(process.env.NEXT_PUBLIC_API_URL);
}

export function startTracker(): void {
  if (started || typeof window === 'undefined' || !analyticsEnabled()) return;
  started = true;

  // Client-side navigations change the URL through the History API.
  for (const method of ['pushState', 'replaceState'] as const) {
    const original = window.history[method];
    window.history[method] = function (this: History, ...args: Parameters<History['pushState']>) {
      const result = original.apply(this, args);
      try {
        startPage();
      } catch {
        // never break navigation
      }
      return result;
    };
  }
  window.addEventListener('popstate', () => startPage());

  document.addEventListener('click', onClick, { capture: true, passive: true });
  document.addEventListener('scroll', onScroll, { capture: true, passive: true });

  document.addEventListener('visibilitychange', () => {
    if (!page) return;
    if (document.visibilityState === 'hidden') {
      finishPage(true);
    } else if (page.visibleSince === null) {
      page.visibleSince = Date.now();
    }
  });
  // pagehide fires on tab close / navigation away, including when the page goes into the bfcache.
  window.addEventListener('pagehide', () => finishPage(true));

  startPage();
}
