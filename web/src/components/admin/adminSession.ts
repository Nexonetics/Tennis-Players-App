'use client';

import { useSyncExternalStore } from 'react';
import { isOptedOut, setOptOut } from '@/lib/analytics/tracker';

// The admin password lives in sessionStorage: it is forgotten when the tab closes.
const KEY_STORAGE = 'ss_admin_key';

const listeners = new Set<() => void>();
const notify = () => listeners.forEach((listener) => listener());
const subscribe = (listener: () => void) => {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
};
const noopSubscribe = () => () => undefined;

function readKey(): string | null {
  try {
    return window.sessionStorage.getItem(KEY_STORAGE);
  } catch {
    return null;
  }
}

export function saveAdminKey(key: string | null): void {
  try {
    if (key) window.sessionStorage.setItem(KEY_STORAGE, key);
    else window.sessionStorage.removeItem(KEY_STORAGE);
  } catch {
    // storage blocked: the key just isn't remembered
  }
  notify();
}

export function useAdminKey(): string | null {
  return useSyncExternalStore(subscribe, readKey, () => null);
}

/** False during the static prerender and hydration, true once running in the browser. */
export function useHydrated(): boolean {
  return useSyncExternalStore(noopSubscribe, () => true, () => false);
}

export function useTrackingExcluded(): [boolean, (excluded: boolean) => void] {
  const excluded = useSyncExternalStore(subscribe, isOptedOut, () => false);
  return [
    excluded,
    (value: boolean) => {
      setOptOut(value);
      notify();
    },
  ];
}
