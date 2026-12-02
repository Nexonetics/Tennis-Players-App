'use client';

import React, { useCallback, useState } from 'react';
import Link from 'next/link';
import { ArrowLeft, Eye, EyeOff, Loader2, Lock, LogOut, RefreshCw } from 'lucide-react';
import { SportsSearchLogo } from '@/components/ui/SportsSearchLogo';
import { adminApi, AdminAuthError } from '@/lib/analytics/adminApi';
import { saveAdminKey, useAdminKey, useHydrated, useTrackingExcluded } from '@/components/admin/adminSession';
import { useAdminQuery, useVisibleInterval } from '@/components/admin/useAdminQuery';
import { OverviewTab } from '@/components/admin/OverviewTab';
import { VisitorsTab } from '@/components/admin/VisitorsTab';
import { EventsTab } from '@/components/admin/EventsTab';
import { SessionDrawer } from '@/components/admin/SessionDrawer';
import { ErrorBanner, Segmented, Spinner } from '@/components/admin/ui';
import { fmtNumber, fmtTime } from '@/components/admin/format';

type Tab = 'overview' | 'visitors' | 'live' | 'events';

const RANGES = [
  { value: 1, label: '24h' },
  { value: 7, label: '7 days' },
  { value: 30, label: '30 days' },
  { value: 90, label: '90 days' },
];

function LoginForm({ notice, onSignedIn }: { notice: string | null; onSignedIn: (key: string) => void }) {
  const [password, setPassword] = useState('');
  const [error, setError] = useState<string | null>(notice);
  const [checking, setChecking] = useState(false);

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    const key = password.trim();
    if (!key) return;
    setChecking(true);
    setError(null);
    try {
      await adminApi.overview(key, 1);
      onSignedIn(key);
    } catch (err) {
      setError(err instanceof AdminAuthError ? 'That password is not correct.' : 'Could not reach the server. Try again in a moment.');
    } finally {
      setChecking(false);
    }
  };

  return (
    <div className="min-h-dvh flex items-center justify-center px-4 py-10 bg-[#F8FAFC]">
      <form onSubmit={submit} className="w-full max-w-sm bg-white border border-slate-100 rounded-3xl shadow-xs p-6 sm:p-8">
        <SportsSearchLogo />
        <h1 className="mt-6 text-xl font-bold text-slate-900">Admin analytics</h1>
        <p className="mt-1 text-sm text-slate-500">Enter the admin password to see who is visiting the site.</p>
        <label className="block mt-6">
          <span className="text-xs font-semibold text-slate-600">Admin password</span>
          <span className="relative block mt-1.5">
            <Lock className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-slate-400" aria-hidden />
            <input
              type="password"
              autoComplete="current-password"
              autoFocus
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              className="w-full h-11 rounded-2xl border border-slate-200 bg-white pl-9 pr-3 text-sm outline-none focus:border-[#FA2E72] focus:ring-2 focus:ring-pink-100"
            />
          </span>
        </label>
        {error && (
          <p className="mt-3 text-sm text-rose-700" role="alert">
            {error}
          </p>
        )}
        <button
          type="submit"
          disabled={checking || !password.trim()}
          className="mt-5 w-full h-11 rounded-2xl bg-[#FA2E72] hover:bg-[#E02263] disabled:opacity-50 text-white text-sm font-semibold inline-flex items-center justify-center gap-2 cursor-pointer disabled:cursor-not-allowed transition-colors"
        >
          {checking && <Loader2 className="w-4 h-4 animate-spin" aria-hidden />}
          Sign in
        </button>
        <Link href="/" className="mt-5 inline-flex items-center gap-1.5 text-sm text-slate-500 hover:text-slate-800">
          <ArrowLeft className="w-4 h-4" /> Back to the site
        </Link>
      </form>
    </div>
  );
}

function Dashboard({ adminKey, onAuthError, onSignOut }: { adminKey: string; onAuthError: () => void; onSignOut: () => void }) {
  const [tab, setTab] = useState<Tab>('overview');
  const [days, setDays] = useState(7);
  const [refreshToken, setRefreshToken] = useState(0);
  const [openSession, setOpenSession] = useState<string | null>(null);
  const [excluded, setExcluded] = useTrackingExcluded();

  const overview = useAdminQuery(
    `${days}|${refreshToken}`,
    (signal) => adminApi.overview(adminKey, days, signal),
    onAuthError,
  );
  // Headline numbers and the "online now" count refresh themselves every minute.
  useVisibleInterval(overview.reload, 60_000);

  const live = overview.data?.live_visitors ?? 0;
  const tabs: { id: Tab; label: React.ReactNode }[] = [
    { id: 'overview', label: 'Overview' },
    { id: 'visitors', label: 'Visitors' },
    {
      id: 'live',
      label: (
        <span className="inline-flex items-center gap-1.5">
          Online now
          <span className={`rounded-full px-1.5 text-[0.7rem] tabular-nums ${live ? 'bg-emerald-100 text-emerald-800' : 'bg-slate-100 text-slate-500'}`}>
            {fmtNumber(live)}
          </span>
        </span>
      ),
    },
    { id: 'events', label: 'Clicks & events' },
  ];

  const closeDrawer = useCallback(() => setOpenSession(null), []);

  return (
    <div className="min-h-dvh md:h-dvh md:overflow-y-auto bg-[#F8FAFC]">
      <header className="sticky top-0 z-30 bg-white/90 backdrop-blur border-b border-slate-100">
        <div className="max-w-[1400px] mx-auto px-4 sm:px-6 pt-3 flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <Link href="/" aria-label="SportsSearch home" className="rounded-xl">
              <SportsSearchLogo size="sm" />
            </Link>
            <span className="rounded-full bg-slate-900 text-white text-[0.7rem] font-semibold px-2 py-0.5">Admin</span>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <span className="hidden sm:inline-flex items-center gap-2 text-xs text-slate-500">
              <span className={`w-2 h-2 rounded-full ${live ? 'bg-emerald-500 animate-pulse' : 'bg-slate-300'}`} aria-hidden />
              {fmtNumber(live)} online now
            </span>
            {overview.fetchedAt > 0 && (
              <span className="hidden md:inline text-xs text-slate-400">Updated {fmtTime(new Date(overview.fetchedAt).toISOString())}</span>
            )}
            <button
              onClick={() => setRefreshToken((n) => n + 1)}
              className="inline-flex items-center gap-1.5 h-9 px-3 rounded-xl border border-slate-200 bg-white text-sm font-medium text-slate-700 hover:bg-slate-50 cursor-pointer"
            >
              <RefreshCw className={`w-4 h-4 ${overview.loading ? 'animate-spin' : ''}`} aria-hidden />
              Refresh
            </button>
            <button
              onClick={() => setExcluded(!excluded)}
              aria-pressed={excluded}
              title={excluded ? 'Your own visits from this browser are not counted' : 'Your own visits from this browser are being counted'}
              className={`inline-flex items-center gap-1.5 h-9 px-3 rounded-xl border text-sm font-medium cursor-pointer ${
                excluded ? 'border-emerald-200 bg-emerald-50 text-emerald-800' : 'border-amber-200 bg-amber-50 text-amber-800'
              }`}
            >
              {excluded ? <EyeOff className="w-4 h-4" aria-hidden /> : <Eye className="w-4 h-4" aria-hidden />}
              <span className="hidden sm:inline">{excluded ? 'Not tracking me' : 'Tracking me'}</span>
            </button>
            <button
              onClick={onSignOut}
              className="inline-flex items-center gap-1.5 h-9 px-3 rounded-xl text-sm font-medium text-slate-500 hover:text-slate-900 hover:bg-slate-100 cursor-pointer"
            >
              <LogOut className="w-4 h-4" aria-hidden />
              <span className="hidden sm:inline">Sign out</span>
            </button>
          </div>
        </div>
        <div className="max-w-[1400px] mx-auto px-4 sm:px-6 py-2 flex flex-wrap items-center justify-between gap-3">
          <nav aria-label="Admin sections" className="flex gap-1 overflow-x-auto -mx-1 px-1">
            {tabs.map((t) => (
              <button
                key={t.id}
                onClick={() => setTab(t.id)}
                aria-current={tab === t.id ? 'page' : undefined}
                className={`h-9 px-3.5 rounded-xl text-sm font-semibold whitespace-nowrap cursor-pointer transition-colors ${
                  tab === t.id ? 'bg-[#FDF2F4] text-[#E02263]' : 'text-slate-500 hover:text-slate-900 hover:bg-slate-50'
                }`}
              >
                {t.label}
              </button>
            ))}
          </nav>
          {tab !== 'live' && <Segmented label="Time period" value={days} onChange={setDays} options={RANGES} />}
        </div>
      </header>

      <main className="max-w-[1400px] mx-auto px-4 sm:px-6 py-5 pb-16">
        {tab === 'overview' && (
          <>
            {overview.error && <ErrorBanner message={overview.error} onRetry={overview.reload} />}
            {!overview.data && overview.loading && <Spinner label="Loading analytics" />}
            {overview.data && (
              <div className={`transition-opacity ${overview.loading ? 'opacity-70' : ''}`}>
                <OverviewTab data={overview.data} />
              </div>
            )}
          </>
        )}
        {tab === 'visitors' && (
          <VisitorsTab adminKey={adminKey} days={days} refreshToken={refreshToken} onOpenSession={setOpenSession} onAuthError={onAuthError} />
        )}
        {tab === 'live' && (
          <VisitorsTab live adminKey={adminKey} days={1} refreshToken={refreshToken} onOpenSession={setOpenSession} onAuthError={onAuthError} />
        )}
        {tab === 'events' && (
          <EventsTab adminKey={adminKey} days={days} refreshToken={refreshToken} onOpenSession={setOpenSession} onAuthError={onAuthError} />
        )}
      </main>

      {openSession && (
        <SessionDrawer
          adminKey={adminKey}
          sessionId={openSession}
          onClose={closeDrawer}
          onSelectSession={setOpenSession}
          onAuthError={onAuthError}
        />
      )}
    </div>
  );
}

export default function AdminPage() {
  const hydrated = useHydrated();
  const adminKey = useAdminKey();
  const [, setExcluded] = useTrackingExcluded();
  const [notice, setNotice] = useState<string | null>(null);

  const handleAuthError = useCallback(() => {
    saveAdminKey(null);
    setNotice('Your session expired or the password changed. Please sign in again.');
  }, []);

  if (!hydrated) return <Spinner label="Loading" />;

  if (!adminKey) {
    return (
      <LoginForm
        key={notice ?? 'login'}
        notice={notice}
        onSignedIn={(key) => {
          // Admins usually don't want their own browsing in the numbers; they can switch this back.
          setExcluded(true);
          setNotice(null);
          saveAdminKey(key);
        }}
      />
    );
  }

  return (
    <Dashboard
      adminKey={adminKey}
      onAuthError={handleAuthError}
      onSignOut={() => {
        setNotice(null);
        saveAdminKey(null);
      }}
    />
  );
}
