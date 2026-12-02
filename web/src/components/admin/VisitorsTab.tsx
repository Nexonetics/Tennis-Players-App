'use client';

import React, { useState } from 'react';
import { Search } from 'lucide-react';
import { adminApi } from '@/lib/analytics/adminApi';
import { useDebouncedValue } from '@/hooks/useDebouncedValue';
import { Pagination } from '@/components/ui/Pagination';
import { Card, DeviceIcon, EmptyState, ErrorBanner, Spinner, TotalLabel } from './ui';
import { useAdminQuery, useVisibleInterval } from './useAdminQuery';
import { flag, fmtDateTime, fmtDuration, placeName, timeAgo } from './format';

const PAGE_SIZE = 25;

export function VisitorsTab({
  adminKey,
  days,
  live = false,
  refreshToken,
  onOpenSession,
  onAuthError,
}: {
  adminKey: string;
  days: number;
  live?: boolean;
  refreshToken: number;
  onOpenSession: (id: string) => void;
  onAuthError: () => void;
}) {
  const [search, setSearch] = useState('');
  const q = useDebouncedValue(search.trim(), 350);
  // Changing the search or period goes back to page 1.
  const filterKey = `${q}|${days}|${live}`;
  const [paging, setPaging] = useState({ filterKey, page: 1 });
  const page = paging.filterKey === filterKey ? paging.page : 1;
  const setPage = (next: number) => setPaging({ filterKey, page: next });
  const [tick, setTick] = useState(0);

  const { data, fetchedAt, error, loading, reload } = useAdminQuery(
    JSON.stringify({ days, q, page, live, refreshToken }),
    (signal) =>
      adminApi.sessions(adminKey, { days, q: q || undefined, live, limit: PAGE_SIZE, offset: (page - 1) * PAGE_SIZE }, signal),
    onAuthError,
  );
  // The live view refreshes itself; "x seconds ago" labels tick between refreshes.
  useVisibleInterval(reload, 15_000, live);
  useVisibleInterval(() => setTick(Date.now()), 5_000, live);
  const now = Math.max(fetchedAt, tick);

  const totalPages = data ? Math.ceil(data.total / PAGE_SIZE) : 0;

  return (
    <Card
      title={live ? 'Online now' : 'Visits'}
      subtitle={
        live
          ? 'Visitors active in the last 5 minutes · updates every 15 seconds'
          : 'Every visit, most recently active first. Select a row to see the full click-by-click timeline.'
      }
      action={data && <TotalLabel total={data.total} noun={live ? 'visitor' : 'visit'} />}
      bodyClassName="p-0"
    >
      <div className="px-4 sm:px-5 pt-3 pb-3">
        <label className="relative block max-w-md">
          <span className="sr-only">Search visits</span>
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400" aria-hidden />
          <input
            type="search"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search IP, city, country, page, browser, ISP…"
            className="w-full h-10 rounded-2xl border border-slate-200 bg-white pl-9 pr-3 text-sm outline-none focus:border-[#FA2E72] focus:ring-2 focus:ring-pink-100"
          />
        </label>
      </div>

      {error && (
        <div className="px-4 sm:px-5 pb-4">
          <ErrorBanner message={error} onRetry={reload} />
        </div>
      )}
      {!data && loading && <Spinner label="Loading visits" />}
      {data && !data.items.length && (
        <EmptyState>{live ? 'Nobody is on the site right now' : q ? 'No visits match your search' : 'No visits in this period yet'}</EmptyState>
      )}

      {data && data.items.length > 0 && (
        <div className={`overflow-x-auto transition-opacity ${loading ? 'opacity-60' : ''}`}>
          <table className="w-full text-sm min-w-[900px]">
            <thead>
              <tr className="text-left text-[0.7rem] font-semibold uppercase tracking-wide text-slate-400 border-y border-slate-100 bg-slate-50/60">
                <th className="font-semibold px-4 sm:px-5 py-2">Last active</th>
                <th className="font-semibold px-3 py-2">Location</th>
                <th className="font-semibold px-3 py-2">IP address</th>
                <th className="font-semibold px-3 py-2">Device</th>
                <th className="font-semibold px-3 py-2">Source</th>
                <th className="font-semibold px-3 py-2">{live ? 'Current page' : 'Pages'}</th>
                <th className="font-semibold px-3 py-2 text-right">Views</th>
                <th className="font-semibold px-3 py-2 text-right">Clicks</th>
                <th className="font-semibold px-4 sm:px-5 py-2 text-right">Duration</th>
              </tr>
            </thead>
            <tbody>
              {data.items.map((s) => (
                <tr
                  key={s.id}
                  onClick={() => onOpenSession(s.id)}
                  onKeyDown={(e) => (e.key === 'Enter' || e.key === ' ') && (e.preventDefault(), onOpenSession(s.id))}
                  tabIndex={0}
                  className="border-b border-slate-50 hover:bg-[#FDF2F4]/50 cursor-pointer focus-visible:outline-2 focus-visible:outline-[#FA2E72]"
                >
                  <td className="px-4 sm:px-5 py-2.5 whitespace-nowrap">
                    <span className="block font-medium text-slate-800">{timeAgo(s.last_seen_at, now)}</span>
                    <span className="block text-xs text-slate-400">{fmtDateTime(s.started_at)}</span>
                  </td>
                  <td className="px-3 py-2.5 max-w-[220px]">
                    <span className="flex items-center gap-2 min-w-0">
                      <span aria-hidden className="text-base leading-none">
                        {flag(s.location.country_code)}
                      </span>
                      <span className="min-w-0">
                        <span className="block truncate text-slate-800">{placeName(s.location)}</span>
                        {s.location.isp && <span className="block truncate text-xs text-slate-400">{s.location.isp}</span>}
                      </span>
                    </span>
                  </td>
                  <td className="px-3 py-2.5 font-mono text-[0.8rem] text-slate-600 whitespace-nowrap">{s.ip ?? '—'}</td>
                  <td className="px-3 py-2.5 whitespace-nowrap">
                    <span className="flex items-center gap-2">
                      <DeviceIcon type={s.device.type} />
                      <span>
                        <span className="block text-slate-800">{s.device.browser ?? 'Unknown'}</span>
                        <span className="block text-xs text-slate-400">{[s.device.os, s.device.os_version].filter(Boolean).join(' ')}</span>
                      </span>
                    </span>
                  </td>
                  <td className="px-3 py-2.5 max-w-[160px] truncate text-slate-600">
                    {s.source.utm_source ?? s.source.referrer_domain ?? <span className="text-slate-400">Direct</span>}
                  </td>
                  <td className="px-3 py-2.5 max-w-[220px]">
                    {live ? (
                      <span className="block truncate text-slate-800">{s.exit_path ?? s.landing_path}</span>
                    ) : (
                      <span className="block truncate text-slate-600" title={`${s.landing_path} → ${s.exit_path ?? s.landing_path}`}>
                        {s.landing_path}
                        {s.exit_path && s.exit_path !== s.landing_path && <span className="text-slate-400"> → {s.exit_path}</span>}
                      </span>
                    )}
                  </td>
                  <td className="px-3 py-2.5 text-right tabular-nums text-slate-800">{s.pageviews}</td>
                  <td className="px-3 py-2.5 text-right tabular-nums text-slate-800">{s.clicks}</td>
                  <td className="px-4 sm:px-5 py-2.5 text-right tabular-nums text-slate-600 whitespace-nowrap">
                    {fmtDuration(s.duration_seconds)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {totalPages > 1 && (
        <div className="px-4 sm:px-5 py-3">
          <Pagination page={page} totalPages={totalPages} onPageChange={setPage} />
        </div>
      )}
    </Card>
  );
}
