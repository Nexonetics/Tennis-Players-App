'use client';

import React, { useEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { Check, Copy, ExternalLink, MapPin, X } from 'lucide-react';
import { adminApi, type EventInfo, type SessionDetail } from '@/lib/analytics/adminApi';
import { useAdminQuery } from './useAdminQuery';
import { DeviceIcon, ErrorBanner, eventIcon, Spinner } from './ui';
import { flag, fmtDateTime, fmtDuration, fmtTime, placeName, plural } from './format';

function CopyButton({ value }: { value: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <button
      type="button"
      onClick={() => {
        navigator.clipboard?.writeText(value).then(() => {
          setCopied(true);
          setTimeout(() => setCopied(false), 1200);
        }, () => undefined);
      }}
      className="inline-flex items-center justify-center w-7 h-7 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-100 cursor-pointer"
      aria-label={copied ? 'Copied' : 'Copy'}
    >
      {copied ? <Check className="w-3.5 h-3.5" /> : <Copy className="w-3.5 h-3.5" />}
    </button>
  );
}

function Field({ label, children, mono = false }: { label: string; children: React.ReactNode; mono?: boolean }) {
  return (
    <div className="min-w-0">
      <dt className="text-[0.7rem] font-semibold uppercase tracking-wide text-slate-400">{label}</dt>
      <dd className={`mt-0.5 text-sm text-slate-800 break-words ${mono ? 'font-mono text-[0.8rem]' : ''}`}>
        {children ?? <span className="text-slate-300">—</span>}
      </dd>
    </div>
  );
}

function describeEvent(e: EventInfo): React.ReactNode {
  switch (e.type) {
    case 'pageview':
      return (
        <>
          Viewed <span className="font-semibold text-slate-900 break-all">{e.path}</span>
          {e.query && <span className="block text-xs text-slate-500 break-all">{e.query}</span>}
          {e.title && <span className="block text-xs text-slate-500 truncate">{e.title}</span>}
        </>
      );
    case 'click': {
      const t = e.target;
      return (
        <>
          Clicked{' '}
          <code className="rounded bg-slate-100 px-1 text-[0.72rem] text-slate-600">{t?.tag ?? '?'}</code>{' '}
          <span className="font-semibold text-slate-900">“{t?.text || e.data.label || 'no text'}”</span>
          {t?.href && (
            <span className="block text-xs text-slate-500 truncate">
              → {t.href}
              {e.data.outbound ? ' (external)' : ''}
            </span>
          )}
          <span className="block text-[0.7rem] text-slate-400">
            on {e.path}
            {e.data.x !== undefined && ` · at ${e.data.x}, ${e.data.y}`}
            {e.data.viewport_width ? ` in a ${e.data.viewport_width}px-wide window` : ''}
          </span>
        </>
      );
    }
    case 'engagement':
      return (
        <>
          Spent <span className="font-semibold text-slate-900">{fmtDuration((e.duration_ms ?? 0) / 1000)}</span> on {e.path}
          {e.data.scroll_depth !== undefined && <span className="text-slate-500"> · scrolled {e.data.scroll_depth}%</span>}
        </>
      );
    case 'custom':
      return (
        <>
          Event <span className="font-semibold text-slate-900">{e.data.name ?? 'custom'}</span> on {e.path}
          {e.data.props && (
            <code className="block text-[0.7rem] text-slate-500 truncate">{JSON.stringify(e.data.props)}</code>
          )}
        </>
      );
  }
}

export function SessionDrawer({
  adminKey,
  sessionId,
  onClose,
  onSelectSession,
  onAuthError,
}: {
  adminKey: string;
  sessionId: string;
  onClose: () => void;
  onSelectSession: (id: string) => void;
  onAuthError: () => void;
}) {
  const query = useAdminQuery(sessionId, (signal) => adminApi.session(adminKey, sessionId, signal), onAuthError);
  // While switching to another visit, don't keep showing the previous one.
  const detail: SessionDetail | null = query.loading ? null : query.data;
  const error = query.error;
  const closeRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    closeRef.current?.focus();
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onClose]);

  const s = detail?.session;

  return createPortal(
    <div className="fixed inset-0 z-50 flex justify-end" role="dialog" aria-modal="true" aria-label="Visit details">
      <button className="absolute inset-0 bg-slate-900/30 animate-fade-in cursor-default" aria-label="Close" onClick={onClose} tabIndex={-1} />
      <div className="relative h-full w-full max-w-2xl bg-[#F8FAFC] shadow-2xl overflow-y-auto">
        <div className="sticky top-0 z-10 flex items-center justify-between gap-3 bg-white/95 backdrop-blur border-b border-slate-100 px-5 py-3">
          <div className="min-w-0">
            <p className="text-xs font-medium text-slate-500">Visit</p>
            <p className="font-semibold text-slate-900 truncate">
              {s ? (
                <>
                  <span className="mr-2" aria-hidden>
                    {flag(s.location.country_code)}
                  </span>
                  {placeName(s.location)}
                </>
              ) : (
                'Loading…'
              )}
            </p>
          </div>
          <button
            ref={closeRef}
            onClick={onClose}
            className="inline-flex items-center justify-center w-9 h-9 rounded-xl text-slate-500 hover:bg-slate-100 cursor-pointer"
            aria-label="Close visit details"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        <div className="p-5 flex flex-col gap-4">
          {error && <ErrorBanner message={error} onRetry={query.reload} />}
          {!detail && !error && <Spinner label="Loading visit" />}

          {s && detail && (
            <>
              <section className="bg-white border border-slate-100 rounded-3xl p-5">
                <dl className="grid grid-cols-2 sm:grid-cols-3 gap-4">
                  <Field label="IP address" mono>
                    {s.ip ? (
                      <span className="inline-flex items-center gap-1">
                        {s.ip}
                        <CopyButton value={s.ip} />
                      </span>
                    ) : null}
                  </Field>
                  <Field label="Location">{placeName(s.location)}</Field>
                  <Field label="Network / ISP">{s.location.isp}</Field>
                  <Field label="Started">{fmtDateTime(s.started_at)}</Field>
                  <Field label="Last active">{fmtDateTime(s.last_seen_at)}</Field>
                  <Field label="Duration">
                    {fmtDuration(s.duration_seconds)}
                    <span className="text-slate-400"> · {fmtDuration(s.engaged_seconds)} engaged</span>
                  </Field>
                  <Field label="Pages / clicks">
                    {plural(s.pageviews, 'page')} · {plural(s.clicks, 'click')}
                  </Field>
                  <Field label="Visitor timezone">{s.device.timezone ?? s.location.timezone}</Field>
                  <Field label="Coordinates">
                    {s.location.latitude !== null && s.location.longitude !== null ? (
                      <a
                        href={`https://www.openstreetmap.org/?mlat=${s.location.latitude}&mlon=${s.location.longitude}#map=10/${s.location.latitude}/${s.location.longitude}`}
                        target="_blank"
                        rel="noopener noreferrer"
                        className="inline-flex items-center gap-1 text-[#E02263] hover:underline"
                      >
                        <MapPin className="w-3.5 h-3.5" />
                        {s.location.latitude.toFixed(2)}, {s.location.longitude.toFixed(2)}
                      </a>
                    ) : null}
                  </Field>
                </dl>
              </section>

              <section className="bg-white border border-slate-100 rounded-3xl p-5">
                <h3 className="text-sm font-semibold text-slate-900 mb-3 flex items-center gap-2">
                  <DeviceIcon type={s.device.type} /> Device
                </h3>
                <dl className="grid grid-cols-2 sm:grid-cols-3 gap-4">
                  <Field label="Browser">{[s.device.browser, s.device.browser_version].filter(Boolean).join(' ')}</Field>
                  <Field label="Operating system">{[s.device.os, s.device.os_version].filter(Boolean).join(' ')}</Field>
                  <Field label="Device">
                    <span className="capitalize">{s.device.type}</span>
                    {(s.device.brand || s.device.model) && (
                      <span className="text-slate-500"> · {[s.device.brand, s.device.model].filter(Boolean).join(' ')}</span>
                    )}
                  </Field>
                  <Field label="Screen">{s.device.screen}</Field>
                  <Field label="Window">{s.device.viewport}</Field>
                  <Field label="Language">{s.device.language}</Field>
                </dl>
                {s.device.user_agent && (
                  <p className="mt-4 rounded-xl bg-slate-50 px-3 py-2 font-mono text-[0.72rem] text-slate-500 break-all">
                    {s.device.user_agent}
                  </p>
                )}
              </section>

              <section className="bg-white border border-slate-100 rounded-3xl p-5">
                <h3 className="text-sm font-semibold text-slate-900 mb-3">How they arrived</h3>
                <dl className="grid grid-cols-2 sm:grid-cols-3 gap-4">
                  <Field label="Referrer">
                    {/* Referrers arrive through a public endpoint: only link real http(s) URLs. */}
                    {s.source.referrer && !/^https?:\/\//i.test(s.source.referrer) ? (
                      <span className="break-all">{s.source.referrer}</span>
                    ) : s.source.referrer ? (
                      <a href={s.source.referrer} target="_blank" rel="noopener noreferrer nofollow" className="inline-flex items-center gap-1 text-[#E02263] hover:underline break-all">
                        {s.source.referrer_domain ?? s.source.referrer}
                        <ExternalLink className="w-3 h-3 shrink-0" />
                      </a>
                    ) : (
                      'Direct / none'
                    )}
                  </Field>
                  <Field label="Landing page">{s.landing_path}</Field>
                  <Field label="Exit page">{s.exit_path}</Field>
                  {(['utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content'] as const)
                    .filter((k) => s.source[k])
                    .map((k) => (
                      <Field key={k} label={k.replace('_', ' ')}>
                        {s.source[k]}
                      </Field>
                    ))}
                </dl>
              </section>

              <section className="bg-white border border-slate-100 rounded-3xl p-5">
                <h3 className="text-sm font-semibold text-slate-900 mb-3">
                  Timeline <span className="font-normal text-slate-400">· {plural(detail.events.length, 'event')}</span>
                </h3>
                {detail.events.length ? (
                  <ol className="relative border-l border-slate-100 ml-3">
                    {detail.events.map((e) => {
                      const Icon = eventIcon(e.type);
                      return (
                        <li key={e.id} className="relative pl-6 pb-4 last:pb-0">
                          <span className="absolute -left-3 top-0 flex items-center justify-center w-6 h-6 rounded-full bg-white border border-slate-200">
                            <Icon className="w-3 h-3 text-slate-500" aria-hidden />
                          </span>
                          <p className="text-[0.7rem] font-medium text-slate-400 tabular-nums">{fmtTime(e.occurred_at)}</p>
                          <div className="text-sm text-slate-700 min-w-0">{describeEvent(e)}</div>
                        </li>
                      );
                    })}
                  </ol>
                ) : (
                  <p className="text-sm text-slate-400">No events stored{s.device.is_bot ? ' (bot visits keep counts only)' : ''}.</p>
                )}
              </section>

              <section className="bg-white border border-slate-100 rounded-3xl p-5">
                <h3 className="text-sm font-semibold text-slate-900">
                  This visitor <span className="font-normal text-slate-400">· {plural(detail.visitor.visit_count, 'visit')}, first seen {fmtDateTime(detail.visitor.first_seen_at)}</span>
                </h3>
                <p className="text-xs text-slate-400 mt-0.5 mb-3 font-mono break-all">{s.visitor_id}</p>
                <ul className="flex flex-col gap-1">
                  {detail.visitor.recent_visits.map((v) => (
                    <li key={v.id}>
                      <button
                        onClick={() => onSelectSession(v.id)}
                        disabled={v.id === s.id}
                        className="w-full flex items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm hover:bg-slate-50 disabled:bg-[#FDF2F4] disabled:cursor-default cursor-pointer"
                      >
                        <span className="min-w-0 truncate">
                          <span className="mr-2" aria-hidden>
                            {flag(v.country_code)}
                          </span>
                          {fmtDateTime(v.started_at)}
                          <span className="text-slate-400"> · landed on {v.landing_path}</span>
                        </span>
                        <span className="shrink-0 text-xs text-slate-500">{plural(v.pageviews, 'page')}</span>
                      </button>
                    </li>
                  ))}
                </ul>
              </section>
            </>
          )}
        </div>
      </div>
    </div>,
    document.body,
  );
}
