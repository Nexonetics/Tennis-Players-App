'use client';

import React from 'react';
import {
  ArrowDownRight,
  ArrowUpRight,
  Bot,
  Eye,
  HelpCircle,
  Loader2,
  Monitor,
  MousePointerClick,
  Smartphone,
  Sparkles,
  Tablet,
  Timer,
} from 'lucide-react';
import type { EventType } from '@/lib/analytics/adminApi';
import { change, fmtCompact, plural } from './format';

export function Card({
  title,
  subtitle,
  action,
  children,
  className = '',
  bodyClassName = 'p-4 sm:p-5',
}: {
  title?: React.ReactNode;
  subtitle?: React.ReactNode;
  action?: React.ReactNode;
  children: React.ReactNode;
  className?: string;
  bodyClassName?: string;
}) {
  return (
    <section className={`bg-white border border-slate-100 rounded-3xl shadow-xs min-w-0 ${className}`}>
      {(title || action) && (
        <header className="flex items-start justify-between gap-3 px-4 sm:px-5 pt-4 sm:pt-5">
          <div className="min-w-0">
            {title && <h2 className="text-[0.95rem] font-semibold text-slate-900">{title}</h2>}
            {subtitle && <p className="text-xs text-slate-500 mt-0.5">{subtitle}</p>}
          </div>
          {action}
        </header>
      )}
      <div className={bodyClassName}>{children}</div>
    </section>
  );
}

export function StatTile({
  label,
  value,
  current,
  previous,
  lowerIsBetter = false,
  hint,
}: {
  label: string;
  value: string;
  current: number;
  previous: number;
  lowerIsBetter?: boolean;
  hint?: React.ReactNode;
}) {
  const delta = change(current, previous);
  let deltaNode: React.ReactNode = <span className="text-slate-400">No earlier data</span>;
  if (delta !== null) {
    const up = delta >= 0;
    const good = delta === 0 ? null : up !== lowerIsBetter;
    const Icon = up ? ArrowUpRight : ArrowDownRight;
    const tone = good === null ? 'text-slate-500' : good ? 'text-emerald-700' : 'text-rose-700';
    deltaNode = (
      <span className={`inline-flex items-center gap-0.5 font-semibold ${tone}`}>
        <Icon className="w-3.5 h-3.5" aria-hidden />
        <span>
          {Math.abs(delta * 100).toFixed(Math.abs(delta) < 0.1 ? 1 : 0)}%
          <span className="sr-only">{up ? ' up' : ' down'}</span>
        </span>
      </span>
    );
  }
  return (
    <div className="bg-white border border-slate-100 rounded-3xl shadow-xs p-4 min-w-0">
      <p className="text-xs font-medium text-slate-500">{label}</p>
      <p className="text-2xl sm:text-[1.7rem] font-bold text-slate-900 tracking-tight mt-1 tabular-nums">{value}</p>
      <div className="flex flex-wrap items-center gap-x-1.5 gap-y-0.5 mt-1 text-xs">
        {deltaNode}
        {delta !== null && <span className="text-slate-400">vs previous period</span>}
      </div>
      {hint && <div className="text-xs text-slate-500 mt-1.5">{hint}</div>}
    </div>
  );
}

export interface BarRow {
  key: string;
  label: React.ReactNode;
  value: number;
  secondary?: number;
  title?: string;
}

/** Ranked list with a proportional bar behind each row. Values stay visible as text. */
export function BarList({
  rows,
  valueLabel,
  secondaryLabel,
  empty = 'No data yet',
}: {
  rows: BarRow[];
  valueLabel: string;
  secondaryLabel?: string;
  empty?: string;
}) {
  if (!rows.length) return <EmptyState>{empty}</EmptyState>;
  const max = Math.max(...rows.map((r) => r.value), 1);
  return (
    <div>
      <div className="flex justify-between text-[0.7rem] font-semibold uppercase tracking-wide text-slate-400 pb-1.5">
        <span />
        <span className="flex gap-4">
          {secondaryLabel && <span className="w-14 text-right">{secondaryLabel}</span>}
          <span className="w-14 text-right">{valueLabel}</span>
        </span>
      </div>
      <ul className="flex flex-col gap-1">
        {rows.map((row) => (
          <li key={row.key} className="relative flex items-center justify-between gap-3 h-8 px-2 rounded-lg" title={row.title}>
            <span
              aria-hidden
              className="absolute inset-y-0 left-0 rounded-lg bg-[#FDF2F4]"
              style={{ width: `${Math.max((row.value / max) * 100, 1.5)}%` }}
            />
            <span className="relative min-w-0 truncate text-[0.85rem] text-slate-700">{row.label}</span>
            <span className="relative flex gap-4 shrink-0 text-[0.85rem] tabular-nums">
              {secondaryLabel && <span className="w-14 text-right text-slate-500">{fmtCompact(row.secondary)}</span>}
              <span className="w-14 text-right font-semibold text-slate-900">{fmtCompact(row.value)}</span>
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}

export function EmptyState({ children }: { children: React.ReactNode }) {
  return <p className="text-sm text-slate-400 py-6 text-center">{children}</p>;
}

export function Spinner({ label = 'Loading' }: { label?: string }) {
  return (
    <div className="flex items-center justify-center gap-2 py-10 text-sm text-slate-500" role="status">
      <Loader2 className="w-4 h-4 animate-spin text-[#FA2E72]" aria-hidden />
      {label}…
    </div>
  );
}

export function ErrorBanner({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-rose-200 bg-rose-50 px-4 py-3 text-sm text-rose-800" role="alert">
      <span>{message}</span>
      {onRetry && (
        <button onClick={onRetry} className="font-semibold underline underline-offset-2 cursor-pointer">
          Try again
        </button>
      )}
    </div>
  );
}

const EVENT_STYLES: Record<EventType, { label: string; icon: React.ElementType; className: string }> = {
  pageview: { label: 'Page view', icon: Eye, className: 'bg-sky-50 text-sky-800 border-sky-100' },
  click: { label: 'Click', icon: MousePointerClick, className: 'bg-[#FDF2F4] text-[#B0164B] border-pink-100' },
  engagement: { label: 'Time on page', icon: Timer, className: 'bg-amber-50 text-amber-800 border-amber-100' },
  custom: { label: 'Custom', icon: Sparkles, className: 'bg-violet-50 text-violet-800 border-violet-100' },
};

export function EventBadge({ type }: { type: EventType }) {
  const style = EVENT_STYLES[type];
  const Icon = style.icon;
  return (
    <span className={`inline-flex items-center gap-1 rounded-full border px-2 py-0.5 text-[0.72rem] font-semibold whitespace-nowrap ${style.className}`}>
      <Icon className="w-3 h-3" aria-hidden />
      {style.label}
    </span>
  );
}

export function eventIcon(type: EventType): React.ElementType {
  return EVENT_STYLES[type].icon;
}

const DEVICE_ICONS: Record<string, React.ElementType> = {
  desktop: Monitor,
  mobile: Smartphone,
  tablet: Tablet,
  bot: Bot,
};

export function DeviceIcon({ type, className = 'w-4 h-4' }: { type: string | null | undefined; className?: string }) {
  const Icon = DEVICE_ICONS[type ?? ''] ?? HelpCircle;
  return <Icon className={`${className} text-slate-400 shrink-0`} aria-label={type ?? 'unknown device'} />;
}

export function Segmented<T extends string | number>({
  value,
  options,
  onChange,
  label,
}: {
  value: T;
  options: { value: T; label: string }[];
  onChange: (value: T) => void;
  label: string;
}) {
  return (
    <div role="radiogroup" aria-label={label} className="inline-flex rounded-2xl bg-slate-100 p-1">
      {options.map((option) => {
        const active = option.value === value;
        return (
          <button
            key={String(option.value)}
            role="radio"
            aria-checked={active}
            onClick={() => onChange(option.value)}
            className={`px-3 h-8 rounded-xl text-[0.8rem] font-semibold transition-colors cursor-pointer whitespace-nowrap ${
              active ? 'bg-white text-slate-900 shadow-xs' : 'text-slate-500 hover:text-slate-800'
            }`}
          >
            {option.label}
          </button>
        );
      })}
    </div>
  );
}

export function TotalLabel({ total, noun }: { total: number; noun: string }) {
  return (
<span className="text-xs text-slate-500 tabular-nums">{plural(total, noun)}</span>
  );
}
