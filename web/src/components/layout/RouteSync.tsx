'use client';

import { useEffect, useRef } from 'react';
import { usePathname, useRouter } from 'next/navigation';
import { useActiveRoutePath } from '@/hooks/useActiveRoutePath';
import { isActivePath, normalizePath } from '@/lib/nav';

const BASE_PATH = process.env.NEXT_PUBLIC_BASE_PATH || '';
const RECOVERY_COOLDOWN_MS = 10_000;
const RECOVERY_STORAGE_KEY = 'sports_app_route_recovery';

interface RecoveryCandidate {
  rscUrl: string;
  href: string;
}

function getRecoveryCandidates(normalizedPath: string, search: string, hash: string): RecoveryCandidate[] {
  const candidates: RecoveryCandidate[] = [
    {
      rscUrl: `${BASE_PATH}${normalizedPath}/index.txt`,
      href: `${normalizedPath}/${search}${hash}`,
    },
  ];

  // Un-prerendered `/player/<id>/` routes can be rendered via `/player/?id=<id>`.
  if (normalizedPath.startsWith('/player/')) {
    const id = normalizedPath.slice('/player/'.length);
    if (id && !id.includes('/')) {
      const params = new URLSearchParams(search);
      if (!params.has('id')) params.set('id', decodeURIComponent(id));
      candidates.push({
        rscUrl: `${BASE_PATH}/player/index.txt`,
        href: `/player/?${params.toString()}${hash}`,
      });
    }
  }

  return candidates;
}

function wasRecentlyAttempted(href: string): boolean {
  try {
    const raw = window.sessionStorage.getItem(RECOVERY_STORAGE_KEY);
    if (!raw) return false;
    const parsed = JSON.parse(raw) as { href?: string; ts?: number };
    return parsed.href === href && typeof parsed.ts === 'number' && Date.now() - parsed.ts < RECOVERY_COOLDOWN_MS;
  } catch {
    return false;
  }
}

function markAttempted(href: string): void {
  try {
    window.sessionStorage.setItem(RECOVERY_STORAGE_KEY, JSON.stringify({ href, ts: Date.now() }));
  } catch {
    // Ignore storage errors (private browsing or blocked storage).
  }
}

/**
 * Recovers the target static-export route when a static host or SPA fallback
 * serves `/index.html` (Home) for a non-root URL such as `/compare/` or `/rankings/`.
 */
export function RouteSync() {
  const pathname = usePathname();
  const renderedPath = useActiveRoutePath();
  const router = useRouter();
  const attemptedKeyRef = useRef<string | null>(null);

  useEffect(() => {
    const requestedPath = normalizePath(pathname);
    if (renderedPath === '/_not-found' || isActivePath(requestedPath, renderedPath)) {
      return;
    }

    const attemptKey = `${renderedPath}|${requestedPath}${window.location.search}`;
    if (attemptedKeyRef.current === attemptKey) return;
    attemptedKeyRef.current = attemptKey;

    const controller = new AbortController();
    const candidates = getRecoveryCandidates(requestedPath, window.location.search, window.location.hash);

    (async () => {
      for (const candidate of candidates) {
        if (wasRecentlyAttempted(candidate.href)) return;
        try {
          const res = await fetch(candidate.rscUrl, { signal: controller.signal });
          if (!res.ok) continue;
          const contentType = (res.headers.get('content-type') || '').toLowerCase();
          if (contentType.includes('text/html')) continue;
          const text = await res.text();
          if (!text || text.trimStart().startsWith('<')) continue;

          if (!controller.signal.aborted) {
            markAttempted(candidate.href);
            router.replace(candidate.href);
          }
          return;
        } catch {
          if (controller.signal.aborted) return;
        }
      }
    })();

    return () => controller.abort();
  }, [pathname, renderedPath, router]);

  return null;
}
