'use client';

import React, { useState } from 'react';
import { Search } from 'lucide-react';
import { adminApi, type EventInfo, type EventType } from '@/lib/analytics/adminApi';
import { useDebouncedValue } from '@/hooks/useDebouncedValue';
import { Pagination } from '@/components/ui/Pagination';
import { Card, DeviceIcon, EmptyState, ErrorBanner, EventBadge, Segmented, Spinner, TotalLabel } from './ui';
import { useAdminQuery } from './useAdminQuery';
import { flag, fmtDateTime, fmtDuration } from './format';

const PAGE_SIZE = 50;

type Filter = 'all' | EventType;

function detail(e: EventInfo): React.ReactNode {
  switch (e.type) {
    case 'pageview':
      return <span className="text-slate-500 truncate block">{e.title ?? '—'}</span>;
    case 'click':
      return (
        <span className="flex items-center gap-1.5 min-w-0">
          <code className="shrink-0 rounded bg-slate-100 px-1 text-[0.7rem] text-slate-600">{e.target?.tag ?? '?'}</code>
          <span className="truncate text-slate-800">{e.target?.text || e.data.label || '(no text)'}</span>
          {e.target?.href && <span className="truncate text-xs text-slate-400">→ {e.target.href}</span>}
        </span>
      );
    case 'engagement':
      return (
        <span className="text-slate-600">
          {fmtDuration((e.duration_ms ?? 0) / 1000)} on page
          {e.data.scroll_depth !== undefined && <span className="text-slate-400"> · scrolled {e.data.scroll_depth}%</span>}
        </span>
      );
    case 'custom':
      return <span className="text-slate-800">{e.data.name ?? 'custom'}</span>;
  }
}

export function EventsTab({
  adminKey,
  days,
  refreshToken,
  onOpenSession,
  onAuthError,
}: {
  adminKey: string;
  days: number;
  refreshToken: number;
  onOpenSession: (id: string) => void;
  onAuthError: () => void;
}) {
  const [filter, setFilter] = useState<Filter>('click');
  const [search, setSearch] = useState('');
  const q = useDebouncedValue(search.trim(), 350);

  const filterKey = `${filter}|${q}|${days}`;
  const [paging, setPaging] = useState({ filterKey, page: 1 });
  const page = paging.filterKey === filterKey ? paging.page : 1;

  const { data, error, loading, reload } = useAdminQuery(
    JSON.stringify({ filterKey, page, refreshToken }),
    (signal) =>
      adminApi.events(
        adminKey,
        { days, type: filter === 'all' ? undefined : filter, q: q || undefined, limit: PAGE_SIZE, offset: (page - 1) * PAGE_SIZE },
        signal,
      ),
    onAuthError,
  );
  const totalPages = data ? Math.ceil(data.total / PAGE_SIZE) : 0;

  return (
    <Card
      title="Event log"
      subtitle="Every page view, click and time-on-page record, newest first"
      action={data && <TotalLabel total={data.total} noun="event" />}
      bodyClassName="p-0"
    >
      <div className="flex flex-wrap items-center gap-3 px-4 sm:px-5 pt-3 pb-3">
        <div className="overflow-x-auto max-w-full">
          <Segmented
            label="Event type"
            value={filter}
            onChange={setFilter}
            options={[
              { value: 'click', label: 'Clicks' },
              { value: 'pageview', label: 'Page views' },
              { value: 'engagement', label: 'Time on page' },
              { value: 'custom', label: 'Custom' },
              { value: 'all', label: 'All' },
            ]}
          />
        </div>
        <label className="relative block flex-1 min-w-[220px] max-w-md">
          <span className="sr-only">Search events</span>
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400" aria-hidden />
          <input
            type="search"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search page, clicked text, link, IP, city…"
            className="w-full h-10 rounded-2xl border border-slate-200 bg-white pl-9 pr-3 text-sm outline-none focus:border-[#FA2E72] focus:ring-2 focus:ring-pink-100"
          />
        </label>
      </div>

      {error && (
        <div className="px-4 sm:px-5 pb-4">
          <ErrorBanner message={error} onRetry={reload} />
        </div>
      )}
      {!data && loading && <Spinner label="Loading events" />}
      {data && !data.items.length && <EmptyState>{q ? 'No events match your search' : 'No events in this period yet'}</EmptyState>}

      {data && data.items.length > 0 && (
        <div className={`overflow-x-auto transition-opacity ${loading ? 'opacity-60' : ''}`}>
          <table className="w-full text-sm min-w-[900px]">
            <thead>
              <tr className="text-left text-[0.7rem] font-semibold uppercase tracking-wide text-slate-400 border-y border-slate-100 bg-slate-50/60">
                <th className="font-semibold px-4 sm:px-5 py-2">Time</th>
                <th className="font-semibold px-3 py-2">Event</th>
                <th className="font-semibold px-3 py-2">Page</th>
                <th className="font-semibold px-3 py-2">Details</th>
                <th className="font-semibold px-3 py-2">Visitor</th>
                <th className="font-semibold px-4 sm:px-5 py-2">Device</th>
              </tr>
            </thead>
            <tbody>
              {data.items.map((e) => (
                <tr
                  key={e.id}
                  onClick={() => onOpenSession(e.session_id)}
                  onKeyDown={(ev) => (ev.key === 'Enter' || ev.key === ' ') && (ev.preventDefault(), onOpenSession(e.session_id))}
                  tabIndex={0}
                  title="Open this visit"
                  className="border-b border-slate-50 hover:bg-[#FDF2F4]/50 cursor-pointer"
                >
                  <td className="px-4 sm:px-5 py-2.5 whitespace-nowrap text-slate-600 tabular-nums">{fmtDateTime(e.occurred_at)}</td>
                  <td className="px-3 py-2.5">
                    <EventBadge type={e.type} />
                  </td>
                  <td className="px-3 py-2.5 max-w-[180px] truncate text-slate-800" title={`${e.path}${e.query ?? ''}`}>
                    {e.path}
                    {e.query && <span className="text-slate-400">{e.query}</span>}
                  </td>
                  <td className="px-3 py-2.5 max-w-[280px]">{detail(e)}</td>
                  <td className="px-3 py-2.5 max-w-[220px]">
                    <span className="flex items-center gap-2 min-w-0">
                      <span aria-hidden>{flag(e.visitor?.country_code)}</span>
                      <span className="min-w-0">
                        <span className="block truncate text-slate-800">
                          {[e.visitor?.city, e.visitor?.country].filter(Boolean).join(', ') || 'Unknown'}
                        </span>
                        <span className="block font-mono text-[0.72rem] text-slate-400">{e.visitor?.ip ?? '—'}</span>
                      </span>
                    </span>
                  </td>
                  <td className="px-4 sm:px-5 py-2.5 whitespace-nowrap">
                    <span className="flex items-center gap-2 text-slate-600">
                      <DeviceIcon type={e.visitor?.device_type} />
                      {[e.visitor?.browser, e.visitor?.os].filter(Boolean).join(' · ') || 'Unknown'}
                    </span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {totalPages > 1 && (
        <div className="px-4 sm:px-5 py-3">
          <Pagination page={page} totalPages={totalPages} onPageChange={(next) => setPaging({ filterKey, page: next })} />
        </div>
      )}
    </Card>
  );
}
