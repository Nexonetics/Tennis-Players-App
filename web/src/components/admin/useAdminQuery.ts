'use client';

import { useEffect, useRef, useState } from 'react';
import { AdminAuthError } from '@/lib/analytics/adminApi';

interface Result<T> {
  requestKey: string;
  data: T | null;
  error: string | null;
  fetchedAt: number;
}

/**
 * Loads admin data whenever `key` changes, cancelling the previous request.
 * The last result stays available while a refresh is in flight (`loading` is true).
 */
export function useAdminQuery<T>(
  key: string,
  fetcher: (signal: AbortSignal) => Promise<T>,
  onAuthError: () => void,
) {
  const [attempt, setAttempt] = useState(0);
  const requestKey = `${key}#${attempt}`;
  const [result, setResult] = useState<Result<T>>({ requestKey: '', data: null, error: null, fetchedAt: 0 });
  const fetcherRef = useRef(fetcher);
  const authRef = useRef(onAuthError);

  useEffect(() => {
    fetcherRef.current = fetcher;
    authRef.current = onAuthError;
  });

  useEffect(() => {
    const controller = new AbortController();
    fetcherRef.current(controller.signal).then(
      (data) => {
        if (!controller.signal.aborted) setResult({ requestKey, data, error: null, fetchedAt: Date.now() });
      },
      (err: unknown) => {
        if (controller.signal.aborted) return;
        if (err instanceof AdminAuthError) authRef.current();
        const message = err instanceof Error ? err.message : 'Something went wrong';
        setResult((prev) => ({ ...prev, requestKey, error: message }));
      },
    );
    return () => controller.abort();
  }, [requestKey]);

  const current = result.requestKey === requestKey;
  return {
    data: result.data,
    fetchedAt: result.fetchedAt,
    error: current ? result.error : null,
    loading: !current,
    reload: () => setAttempt((n) => n + 1),
  };
}

/** Calls `callback` every `ms` while the tab is visible (and once when it becomes visible again). */
export function useVisibleInterval(callback: () => void, ms: number, enabled = true) {
  const ref = useRef(callback);
  useEffect(() => {
    ref.current = callback;
  });
  useEffect(() => {
    if (!enabled) return;
    const tick = () => {
      if (document.visibilityState === 'visible') ref.current();
    };
    const timer = setInterval(tick, ms);
    const onVisible = () => document.visibilityState === 'visible' && ref.current();
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      clearInterval(timer);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, [ms, enabled]);
}
