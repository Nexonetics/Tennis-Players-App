'use client';

/**
 * Website accounts: talks to the backend's /auth endpoints and keeps the signed-in
 * session in the browser.
 *
 * The session token is sent as `Authorization: Bearer <token>` (the site and the API are
 * on different domains, where cookies are unreliable). "Remember me" keeps it in
 * localStorage for 30 days; otherwise it lives in sessionStorage and ends with the tab.
 */
import { useSyncExternalStore } from 'react';
import { API_BASE_URL } from './api';

export interface AuthUser {
  id: number;
  name: string;
  email: string;
  username: string;
}

interface StoredSession {
  token: string;
  expiresAt: string;
  remember: boolean;
  user: AuthUser;
}

interface SessionResponse {
  token: string;
  expires_at: string;
  user: AuthUser;
}

/** A request the server refused (`status` is the HTTP code) or couldn't be sent (`status` 0). */
export class AuthApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message);
  }
}

const STORAGE_KEY = 'sportssearch-auth';

// --- Storage ---------------------------------------------------------------

function storages(): Storage[] {
  try {
    return [window.sessionStorage, window.localStorage];
  } catch {
    return []; // storage blocked: signed out, and sign-in lasts until the page reloads
  }
}

function readStored(): StoredSession | null {
  for (const storage of storages()) {
    try {
      const raw = storage.getItem(STORAGE_KEY);
      if (!raw) continue;
      const session = JSON.parse(raw) as StoredSession;
      if (typeof session?.token !== 'string' || !session.user) continue;
      if (Date.parse(session.expiresAt) <= Date.now()) {
        storage.removeItem(STORAGE_KEY);
        continue;
      }
      return session;
    } catch {
      // Unreadable entry: treat as signed out.
    }
  }
  return null;
}

function writeStored(session: StoredSession | null) {
  for (const storage of storages()) {
    try {
      storage.removeItem(STORAGE_KEY);
    } catch {}
  }
  if (!session) return;
  try {
    (session.remember ? window.localStorage : window.sessionStorage).setItem(STORAGE_KEY, JSON.stringify(session));
  } catch {}
}

// --- Store (useSyncExternalStore) -----------------------------------------

let current: StoredSession | null | undefined; // undefined: storage not read yet
const listeners = new Set<() => void>();

function getSnapshot(): StoredSession | null {
  if (current === undefined) current = readStored();
  return current;
}

function setSession(session: StoredSession | null) {
  writeStored(session);
  current = session;
  listeners.forEach((listener) => listener());
}

function subscribe(listener: () => void) {
  listeners.add(listener);
  // Another tab signed in or out (localStorage only; sessionStorage is per tab).
  const onStorage = (e: StorageEvent) => {
    if (e.key !== STORAGE_KEY && e.key !== null) return;
    current = readStored();
    listener();
  };
  window.addEventListener('storage', onStorage);
  return () => {
    listeners.delete(listener);
    window.removeEventListener('storage', onStorage);
  };
}

const noopSubscribe = () => () => {};

/**
 * The signed-in user, or null. `ready` is false while the page hydrates (the server
 * render can't see browser storage), so callers can avoid flashing "Login" to a
 * signed-in user.
 */
export function useAuth(): { user: AuthUser | null; ready: boolean } {
  const session = useSyncExternalStore(subscribe, getSnapshot, () => null);
  const ready = useSyncExternalStore(noopSubscribe, () => true, () => false);
  return { user: session?.user ?? null, ready };
}

// --- API -------------------------------------------------------------------

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  let res: Response;
  try {
    res = await fetch(`${API_BASE_URL}${path}`, init);
  } catch {
    throw new AuthApiError("Couldn't reach the server. Check your connection and try again.", 0);
  }
  if (res.status === 204) return undefined as T;
  const body = await res.json().catch(() => null);
  if (!res.ok) {
    const detail = body?.detail;
    const message =
      typeof detail === 'string'
        ? detail
        : res.status === 422
          ? 'Some details look wrong. Check the form and try again.'
          : 'Something went wrong. Please try again.';
    throw new AuthApiError(message, res.status);
  }
  return body as T;
}

const postJson = (body: unknown): RequestInit => ({
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: JSON.stringify(body),
});

const bearer = (token: string) => ({ Authorization: `Bearer ${token}` });

function saveSession(s: SessionResponse, remember: boolean): AuthUser {
  setSession({ token: s.token, expiresAt: s.expires_at, remember, user: s.user });
  return s.user;
}

export async function login(email: string, password: string, remember: boolean): Promise<AuthUser> {
  const s = await request<SessionResponse>('/auth/login', postJson({ email, password, remember }));
  return saveSession(s, remember);
}

/** Creates the account and signs it in (for this tab, like a login without "Remember me"). */
export async function register(name: string, email: string, password: string): Promise<AuthUser> {
  const s = await request<SessionResponse>('/auth/register', postJson({ name, email, password }));
  return saveSession(s, false);
}

export async function logout(): Promise<void> {
  const session = getSnapshot();
  setSession(null); // signed out here even if the server can't be reached
  if (session) {
    await request('/auth/logout', { method: 'POST', headers: bearer(session.token) }).catch(() => {});
  }
}

/**
 * Calls an endpoint that needs a signed-in user. If the server says the session is gone
 * (401), the site signs out too, so the UI shows the logged-out state.
 */
export async function authRequest<T>(
  path: string,
  init: Omit<RequestInit, 'headers'> & { headers?: Record<string, string> } = {},
): Promise<T> {
  const session = getSnapshot();
  if (!session) throw new AuthApiError('Please log in first.', 401);
  try {
    return await request<T>(path, { ...init, headers: { ...init.headers, ...bearer(session.token) } });
  } catch (err) {
    if (err instanceof AuthApiError && err.status === 401 && getSnapshot()?.token === session.token) setSession(null);
    throw err;
  }
}

let verifiedToken: string | null = null;

/**
 * Re-checks the stored session with the server, once per page load: signs out if it has
 * expired or the account was disabled, and picks up a changed name.
 */
export async function verifySession(): Promise<void> {
  const session = getSnapshot();
  if (!session || verifiedToken === session.token) return;
  verifiedToken = session.token;
  try {
    const user = await request<AuthUser>('/auth/me', { headers: bearer(session.token) });
    if (getSnapshot()?.token === session.token) setSession({ ...session, user });
  } catch (err) {
    // Network trouble keeps the session; only a definite "no" from the server ends it.
    if (err instanceof AuthApiError && err.status === 401 && getSnapshot()?.token === session.token) {
      setSession(null);
    }
  }
}
