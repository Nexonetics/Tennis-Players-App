'use client';

import React, { useState } from 'react';
import { ExternalLink } from 'lucide-react';
import type { Overview } from '@/lib/analytics/adminApi';
import { BarList, Card, DeviceIcon, EmptyState, Segmented, StatTile } from './ui';
import { TrafficChart } from './TrafficChart';
import { flag, fmtCompact, fmtDuration, fmtNumber, fmtPercent } from './format';

type PageView = 'top' | 'entry' | 'exit';
type TechView = 'devices' | 'browsers' | 'os' | 'screens' | 'languages';
type PlaceView = 'countries' | 'cities';
type SourceView = 'referrers' | 'campaigns';

export function OverviewTab({ data }: { data: Overview }) {
  const { summary: s, previous: p } = data;
  const [pageView, setPageView] = useState<PageView>('top');
  const [techView, setTechView] = useState<TechView>('devices');
  const [placeView, setPlaceView] = useState<PlaceView>('countries');
  const [sourceView, setSourceView] = useState<SourceView>('referrers');

  const pageRows =
    pageView === 'top'
      ? data.pages.map((r) => ({ key: r.path, label: r.path, value: r.views, secondary: r.visitors }))
      : (pageView === 'entry' ? data.entry_pages : data.exit_pages).map((r) => ({
          key: r.path,
          label: r.path,
          value: r.sessions,
          secondary: r.visitors,
        }));

  const techRows = data[techView].map((r) => ({
    key: r.name,
    label:
      techView === 'devices' ? (
        <span className="flex items-center gap-2 capitalize">
          <DeviceIcon type={r.name} />
          {r.name}
        </span>
      ) : (
        r.name
      ),
    value: r.visitors,
    secondary: r.sessions,
  }));

  const placeRows =
    placeView === 'countries'
      ? data.countries.map((r) => ({
          key: `${r.country_code}-${r.country}`,
          label: (
            <span>
              <span className="mr-2" aria-hidden>
                {flag(r.country_code)}
              </span>
              {r.country}
            </span>
          ),
          value: r.visitors,
          secondary: r.sessions,
        }))
      : data.cities.map((r) => ({
          key: `${r.city}-${r.region}-${r.country_code}`,
          label: (
            <span>
              <span className="mr-2" aria-hidden>
                {flag(r.country_code)}
              </span>
              {r.city}
              {r.region && r.region !== r.city && <span className="text-slate-400">, {r.region}</span>}
            </span>
          ),
          value: r.visitors,
          secondary: r.sessions,
        }));

  const sourceRows =
    sourceView === 'referrers'
      ? data.referrers.map((r) => ({ key: r.source, label: r.source, value: r.visitors, secondary: r.sessions }))
      : data.campaigns.map((r) => {
          const label = [r.source, r.medium, r.campaign].filter(Boolean).join(' / ') || '(not set)';
          return { key: label, label, value: r.visitors, secondary: r.sessions };
        });

  return (
    <div className="flex flex-col gap-4">
      <div className="grid grid-cols-2 lg:grid-cols-3 xl:grid-cols-6 gap-3">
        <StatTile
          label="Visitors"
          value={fmtCompact(s.visitors)}
          current={s.visitors}
          previous={p.visitors}
          hint={`${fmtNumber(s.new_visitors)} new · ${fmtNumber(s.returning_visitors)} returning`}
        />
        <StatTile label="Page views" value={fmtCompact(s.pageviews)} current={s.pageviews} previous={p.pageviews}
          hint={`${s.pages_per_session} pages per visit`} />
        <StatTile label="Visits" value={fmtCompact(s.sessions)} current={s.sessions} previous={p.sessions} />
        <StatTile label="Clicks" value={fmtCompact(s.clicks)} current={s.clicks} previous={p.clicks} />
        <StatTile
          label="Avg. time engaged"
          value={fmtDuration(s.avg_engaged_seconds)}
          current={s.avg_engaged_seconds}
          previous={p.avg_engaged_seconds}
          hint="Time the page was visible, per visit"
        />
        <StatTile
          label="Bounce rate"
          value={fmtPercent(s.bounce_rate, 0)}
          current={s.bounce_rate}
          previous={p.bounce_rate}
          lowerIsBetter
          hint="Visits that viewed only one page"
        />
      </div>

      <Card title="Traffic" subtitle={`Per ${data.range.bucket}, ${data.range.timezone} time`}>
        {data.timeseries.some((point) => point.sessions || point.pageviews) ? (
          <TrafficChart data={data.timeseries} kind={data.range.bucket} />
        ) : (
          <EmptyState>No visits in this period yet. Visits appear here a few seconds after they happen.</EmptyState>
        )}
      </Card>

      <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
        <Card
          title="Pages"
          action={
            <Segmented
              label="Page list"
              value={pageView}
              onChange={setPageView}
              options={[
                { value: 'top', label: 'Top' },
                { value: 'entry', label: 'Entry' },
                { value: 'exit', label: 'Exit' },
              ]}
            />
          }
        >
          <BarList
            rows={pageRows}
            valueLabel={pageView === 'top' ? 'Views' : 'Visits'}
            secondaryLabel="Visitors"
          />
        </Card>

        <Card
          title="Sources"
          action={
            <Segmented
              label="Source list"
              value={sourceView}
              onChange={setSourceView}
              options={[
                { value: 'referrers', label: 'Referrers' },
                { value: 'campaigns', label: 'Campaigns' },
              ]}
            />
          }
        >
          <BarList
            rows={sourceRows}
            valueLabel="Visitors"
            secondaryLabel="Visits"
            empty={sourceView === 'campaigns' ? 'No visits with utm_ tags yet' : 'No data yet'}
          />
        </Card>

        <Card
          title="Locations"
          subtitle="From the visitor's IP address (approximate)"
          action={
            <Segmented
              label="Location list"
              value={placeView}
              onChange={setPlaceView}
              options={[
                { value: 'countries', label: 'Countries' },
                { value: 'cities', label: 'Cities' },
              ]}
            />
          }
        >
          <BarList rows={placeRows} valueLabel="Visitors" secondaryLabel="Visits" />
        </Card>

        <Card
          title="Technology"
          action={
            <select
              aria-label="Technology list"
              value={techView}
              onChange={(e) => setTechView(e.target.value as TechView)}
              className="h-8 rounded-xl border border-slate-200 bg-white px-2 text-[0.8rem] font-semibold text-slate-700 cursor-pointer"
            >
              <option value="devices">Devices</option>
              <option value="browsers">Browsers</option>
              <option value="os">Operating systems</option>
              <option value="screens">Screen sizes</option>
              <option value="languages">Languages</option>
            </select>
          }
        >
          <BarList rows={techRows} valueLabel="Visitors" secondaryLabel="Visits" />
        </Card>
      </div>

      <Card title="Most clicked" subtitle="Links, buttons and other elements visitors clicked">
        {data.clicks.length ? (
          <div className="overflow-x-auto -mx-1">
            <table className="w-full text-sm min-w-[560px]">
              <thead>
                <tr className="text-left text-[0.7rem] font-semibold uppercase tracking-wide text-slate-400">
                  <th className="font-semibold px-1 pb-2">Element</th>
                  <th className="font-semibold px-1 pb-2">Goes to</th>
                  <th className="font-semibold px-1 pb-2 text-right">Pages</th>
                  <th className="font-semibold px-1 pb-2 text-right">Visitors</th>
                  <th className="font-semibold px-1 pb-2 text-right">Clicks</th>
                </tr>
              </thead>
              <tbody>
                {data.clicks.map((c, i) => {
                  const max = data.clicks[0].clicks || 1;
                  return (
                    <tr key={`${c.tag}-${c.text}-${c.href}-${i}`} className="border-t border-slate-50">
                      <td className="px-1 py-2 max-w-[260px]">
                        <span className="flex items-center gap-2 min-w-0">
                          <code className="shrink-0 rounded-md bg-slate-100 px-1.5 py-0.5 text-[0.7rem] text-slate-600">
                            {c.tag ?? '?'}
                          </code>
                          <span className="truncate text-slate-800" title={c.text ?? ''}>
                            {c.text || <span className="text-slate-400">(no text)</span>}
                          </span>
                        </span>
                      </td>
                      <td className="px-1 py-2 max-w-[220px]">
                        {c.href ? (
                          <span className="flex items-center gap-1 truncate text-slate-500" title={c.href}>
                            {c.href.startsWith('http') && <ExternalLink className="w-3 h-3 shrink-0" aria-label="external" />}
                            <span className="truncate">{c.href}</span>
                          </span>
                        ) : (
                          <span className="text-slate-300">—</span>
                        )}
                      </td>
                      <td className="px-1 py-2 text-right tabular-nums text-slate-500">{fmtNumber(c.pages)}</td>
                      <td className="px-1 py-2 text-right tabular-nums text-slate-500">{fmtNumber(c.visitors)}</td>
                      <td className="px-1 py-2 text-right">
                        <span className="inline-flex items-center justify-end gap-2">
                          <span className="hidden sm:block h-1.5 w-16 rounded-full bg-slate-100 overflow-hidden" aria-hidden>
                            <span className="block h-full rounded-full bg-[#FA2E72]" style={{ width: `${(c.clicks / max) * 100}%` }} />
                          </span>
                          <span className="font-semibold tabular-nums text-slate-900 w-10">{fmtCompact(c.clicks)}</span>
                        </span>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        ) : (
          <EmptyState>No clicks recorded in this period yet</EmptyState>
        )}
      </Card>
    </div>
  );
}
