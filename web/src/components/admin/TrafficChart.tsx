'use client';

import React, { useMemo, useState } from 'react';
import { Area, AreaChart, CartesianGrid, Tooltip, XAxis, YAxis, type TooltipContentProps } from 'recharts';
import type { TimePoint } from '@/lib/analytics/adminApi';
import { bucketLabel, bucketTick, fmtCompact, fmtNumber } from './format';

// Validated pair (dataviz validate_palette.js, light surface): CVD ΔE 17.2, contrast >= 3:1.
const SERIES = [
  { key: 'visitors', label: 'Visitors', color: '#FA2E72' },
  { key: 'pageviews', label: 'Page views', color: '#257DE0' },
] as const;

type SeriesKey = (typeof SERIES)[number]['key'];

function ChartTooltip({ active, payload, kind }: TooltipContentProps<number, string> & { kind: 'hour' | 'day' }) {
  if (!active || !payload?.length) return null;
  const point = payload[0].payload as TimePoint;
  return (
    <div className="rounded-xl border border-slate-200 bg-white px-3 py-2 shadow-lg text-xs min-w-[150px]">
      <p className="font-semibold text-slate-900 mb-1.5">{bucketLabel(point.bucket, kind)}</p>
      {SERIES.map((s) => (
        <p key={s.key} className="flex items-center justify-between gap-4 text-slate-600 py-0.5">
          <span className="flex items-center gap-1.5">
            <span className="w-2.5 h-2.5 rounded-full" style={{ background: s.color }} aria-hidden />
            {s.label}
          </span>
          <span className="font-semibold text-slate-900 tabular-nums">{fmtNumber(point[s.key])}</span>
        </p>
      ))}
      <p className="flex items-center justify-between gap-4 text-slate-500 pt-1 mt-1 border-t border-slate-100">
        <span>Sessions</span>
        <span className="tabular-nums">{fmtNumber(point.sessions)}</span>
      </p>
    </div>
  );
}

export function TrafficChart({ data, kind }: { data: TimePoint[]; kind: 'hour' | 'day' }) {
  const [hidden, setHidden] = useState<Set<SeriesKey>>(new Set());
  const totals = useMemo(
    () => ({
      visitors: data.reduce((sum, p) => sum + p.visitors, 0),
      pageviews: data.reduce((sum, p) => sum + p.pageviews, 0),
    }),
    [data],
  );

  const toggle = (key: SeriesKey) =>
    setHidden((prev) => {
      const next = new Set(prev);
      if (next.has(key)) next.delete(key);
      else if (next.size < SERIES.length - 1) next.add(key);
      return next;
    });

  return (
    <div>
      {/* Legend doubles as a series toggle; at least one series always stays visible. */}
      <div className="flex flex-wrap gap-2 mb-3" role="group" aria-label="Chart series">
        {SERIES.map((s) => {
          const on = !hidden.has(s.key);
          return (
            <button
              key={s.key}
              onClick={() => toggle(s.key)}
              aria-pressed={on}
              className={`inline-flex items-center gap-2 rounded-xl border px-3 h-8 text-xs font-semibold cursor-pointer transition-opacity ${
                on ? 'border-slate-200 text-slate-700' : 'border-slate-100 text-slate-400 opacity-60'
              }`}
            >
              <span className="w-2.5 h-2.5 rounded-full" style={{ background: s.color }} aria-hidden />
              {s.label}
              <span className="text-slate-900 tabular-nums">{fmtCompact(totals[s.key])}</span>
            </button>
          );
        })}
      </div>
      <AreaChart
        responsive
        data={data}
        margin={{ top: 8, right: 8, bottom: 0, left: 0 }}
        style={{ width: '100%', height: 260 }}
        accessibilityLayer
      >
        <defs>
          {SERIES.map((s) => (
            <linearGradient key={s.key} id={`fill-${s.key}`} x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stopColor={s.color} stopOpacity={0.16} />
              <stop offset="100%" stopColor={s.color} stopOpacity={0} />
            </linearGradient>
          ))}
        </defs>
        <CartesianGrid vertical={false} stroke="#F1F5F9" />
        <XAxis
          dataKey="bucket"
          tickFormatter={(b: string) => bucketTick(b, kind)}
          tickLine={false}
          axisLine={{ stroke: '#E2E8F0' }}
          tick={{ fill: '#64748B', fontSize: 11 }}
          minTickGap={28}
          tickMargin={8}
        />
        <YAxis
          allowDecimals={false}
          tickLine={false}
          axisLine={false}
          tick={{ fill: '#64748B', fontSize: 11 }}
          tickFormatter={(v: number) => fmtCompact(v)}
          width={40}
        />
        <Tooltip
          content={(props) => <ChartTooltip {...(props as TooltipContentProps<number, string>)} kind={kind} />}
          cursor={{ stroke: '#94A3B8', strokeWidth: 1, strokeDasharray: '3 3' }}
        />
        {SERIES.filter((s) => !hidden.has(s.key))
          .slice()
          .reverse()
          .map((s) => (
            <Area
              key={s.key}
              type="monotone"
              dataKey={s.key}
              name={s.label}
              stroke={s.color}
              strokeWidth={2}
              fill={`url(#fill-${s.key})`}
              dot={false}
              activeDot={{ r: 4, strokeWidth: 2, stroke: '#FFFFFF', fill: s.color }}
              isAnimationActive={false}
            />
          ))}
      </AreaChart>
    </div>
  );
}
