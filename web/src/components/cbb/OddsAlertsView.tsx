'use client';

import React, { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { AlertTriangle, Bell, BellRing, Check, Loader2, Search, Trash2, X } from 'lucide-react';
import { AuthApiError, useAuth, type AuthUser } from '@/lib/auth';
import {
  createOddsAlerts,
  deleteOddsAlert,
  listOddsAlerts,
  parseMoneyline,
  priceMeets,
  type AlertLeague,
  type OddsAlert,
} from '@/lib/oddsAlerts';
import { TeamLogo, formatOdds } from '@/components/cbb/shared';
import type { CbbGame, CollegeBasketballData } from '@/types';

const PRESETS = [100, 150, 200, -110];
const LEAGUE_LABEL: Record<AlertLeague, string> = { men: 'Men', women: 'Women' };

const errorText = (err: unknown) => (err instanceof AuthApiError ? err.message : 'Something went wrong. Please try again.');

const formatDay = (iso: string) =>
  new Date(iso).toLocaleString(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });

/**
 * College Odds "Alerts" tab: signed-in users pick teams and a moneyline, and get an email
 * when the daily odds have the team at that price or better.
 */
export function OddsAlertsView({ data, league, now }: { data: CollegeBasketballData; league: AlertLeague; now: number }) {
  const { user, ready } = useAuth();

  if (!ready) {
    return (
      <div className="flex justify-center py-16">
        <Loader2 className="w-8 h-8 text-brand-pink animate-spin" aria-hidden />
      </div>
    );
  }

  if (!user) {
    return (
      <div className="bg-white rounded-3xl border border-slate-200 shadow-xs p-8 sm:p-10 text-center">
        <span className="mx-auto w-12 h-12 rounded-2xl bg-brand-pink-light text-brand-pink flex items-center justify-center">
          <BellRing className="w-6 h-6" aria-hidden />
        </span>
        <h2 className="mt-4 text-lg font-extrabold text-slate-900">Get an email when your teams hit your price</h2>
        <p className="mt-1 text-sm text-slate-500 max-w-md mx-auto">
          Pick one or more teams and a moneyline like +150. When the daily odds have them at that price or better,
          we&apos;ll email you.
        </p>
        <div className="mt-5 flex flex-wrap justify-center gap-2.5">
          <Link
            href="/login"
            className="px-5 py-2.5 rounded-full bg-brand-pink hover:bg-brand-pink-dark text-white text-sm font-bold shadow-sm transition-colors"
          >
            Log in
          </Link>
          <Link
            href="/register"
            className="px-5 py-2.5 rounded-full border border-slate-200 bg-white hover:bg-slate-50 text-slate-700 text-sm font-bold transition-colors"
          >
            Create account
          </Link>
        </div>
      </div>
    );
  }

  // Keyed by user so switching accounts starts from a clean slate.
  return <AlertsManager key={user.id} user={user} data={data} league={league} now={now} />;
}

function AlertsManager({ user, data, league, now }: { user: AuthUser; data: CollegeBasketballData; league: AlertLeague; now: number }) {
  const [alerts, setAlerts] = useState<OddsAlert[] | null>(null);
  const [loadError, setLoadError] = useState('');
  const [reloadKey, setReloadKey] = useState(0);

  useEffect(() => {
    let cancelled = false;
    listOddsAlerts()
      .then((list) => {
        if (cancelled) return;
        setAlerts(list);
        setLoadError('');
      })
      .catch((err) => !cancelled && setLoadError(errorText(err)));
    return () => {
      cancelled = true;
    };
  }, [reloadKey]);

  const onCreated = (saved: OddsAlert[]) =>
    setAlerts((current) => {
      const ids = new Set(saved.map((a) => a.id));
      return [...saved, ...(current ?? []).filter((a) => !ids.has(a.id))];
    });

  return (
    <div className="grid grid-cols-1 lg:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)] gap-4 items-start">
      <NewAlertForm user={user} data={data} league={league} alerts={alerts ?? []} onCreated={onCreated} />
      <AlertList
        alerts={alerts}
        loadError={loadError}
        onRetry={() => setReloadKey((k) => k + 1)}
        onDeleted={(id) => setAlerts((current) => (current ?? []).filter((a) => a.id !== id))}
        onRestore={(alert) => setAlerts((current) => [alert, ...(current ?? []).filter((a) => a.id !== alert.id)])}
        data={data}
        now={now}
      />
    </div>
  );
}

type Notice = { tone: 'ok' | 'warn' | 'error'; text: string } | null;

const NOTICE_CLASS: Record<'ok' | 'warn' | 'error', string> = {
  ok: 'bg-emerald-50 border-emerald-200 text-emerald-800',
  warn: 'bg-amber-50 border-amber-200 text-amber-900',
  error: 'bg-red-50 border-red-200 text-red-700',
};

function NewAlertForm({
  user,
  data,
  league,
  alerts,
  onCreated,
}: {
  user: AuthUser;
  data: CollegeBasketballData;
  league: AlertLeague;
  alerts: OddsAlert[];
  onCreated: (saved: OddsAlert[]) => void;
}) {
  const leagueData = data.leagues[league];
  const [moneyline, setMoneyline] = useState('+100');
  const [selected, setSelected] = useState<string[]>([]);
  const [query, setQuery] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [notice, setNotice] = useState<Notice>(null);
  const [showMoneylineError, setShowMoneylineError] = useState(false);

  // A Men / Women switch changes the team list, so drop picks from the other league.
  const [pickedFor, setPickedFor] = useState(league);
  if (pickedFor !== league) {
    setPickedFor(league);
    setSelected([]);
    setQuery('');
  }

  const teams = useMemo(
    () => [...(leagueData?.teams ?? [])].sort((a, b) => a.name.localeCompare(b.name)),
    [leagueData]
  );
  const teamsById = useMemo(() => new Map(teams.map((t) => [t.id, t])), [teams]);
  const existing = useMemo(
    () => new Map(alerts.filter((a) => a.league === league).map((a) => [a.team_id, a])),
    [alerts, league]
  );
  const q = query.trim().toLowerCase();
  const filtered = q
    ? teams.filter(
        (t) =>
          t.name.toLowerCase().includes(q) ||
          (t.short_name || '').toLowerCase().includes(q) ||
          (t.abbreviation || '').toLowerCase() === q ||
          (t.conference || '').toLowerCase().includes(q)
      )
    : teams;

  const price = parseMoneyline(moneyline);
  const toggle = (id: string) =>
    setSelected((current) => (current.includes(id) ? current.filter((x) => x !== id) : [...current, id]));

  const handleSubmit = async (e: React.FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    setShowMoneylineError(true);
    if (price === null || selected.length === 0) return;
    setSubmitting(true);
    setNotice(null);
    try {
      const res = await createOddsAlerts(league, selected, price);
      onCreated(res.alerts);
      setSelected([]);
      const names = res.alerts.map((a) => teamsById.get(a.team_id)?.short_name || a.team_name).join(', ');
      if (!res.email_enabled) {
        setNotice({ tone: 'warn', text: `Saved for ${names}, but email isn't switched on for the server yet, so nothing will be sent until it is.` });
      } else if (res.emailed_games > 0) {
        setNotice({
          tone: 'ok',
          text: `Saved for ${names}. ${res.emailed_games} ${res.emailed_games === 1 ? 'game already matches' : 'games already match'}: check your inbox.`,
        });
      } else {
        setNotice({ tone: 'ok', text: `Saved for ${names}. We'll email you when the odds reach ${formatOdds(price)} or better.` });
      }
    } catch (err) {
      setNotice({ tone: 'error', text: errorText(err) });
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <form onSubmit={handleSubmit} noValidate className="bg-white rounded-3xl border border-slate-100 shadow-xs p-4 sm:p-5 flex flex-col gap-4">
      <div>
        <h2 className="flex items-center gap-2 text-base font-extrabold text-slate-900">
          <Bell className="w-4 h-4 text-brand-pink" aria-hidden />
          New moneyline alert
        </h2>
        <p className="mt-1 text-xs sm:text-sm text-slate-500">
          We&apos;ll email <span className="font-semibold text-slate-700">{user.email}</span> when a team&apos;s best
          moneyline is at or better than your price. Odds update once a day, around 8:45am ET.
        </p>
      </div>

      {leagueData?.odds_status !== 'ok' && (
        <p className="flex items-start gap-2 rounded-xl bg-amber-50 border border-amber-200 px-3 py-2 text-xs font-medium text-amber-900">
          <AlertTriangle className="w-4 h-4 shrink-0 text-amber-600" aria-hidden />
          No {leagueData?.title ?? `${LEAGUE_LABEL[league]}'s`} lines are posted right now. Alerts are checked as soon as they are.
        </p>
      )}

      <div>
        <label htmlFor="alert-moneyline" className="text-xs font-bold uppercase tracking-wider text-slate-400">
          Moneyline at or better than
        </label>
        <div className="mt-1.5 flex flex-wrap items-center gap-2">
          <input
            id="alert-moneyline"
            value={moneyline}
            onChange={(e) => setMoneyline(e.target.value)}
            onBlur={() => setShowMoneylineError(true)}
            inputMode="text"
            autoComplete="off"
            aria-invalid={showMoneylineError && price === null ? true : undefined}
            aria-describedby="alert-moneyline-help"
            className={`w-28 rounded-xl border bg-white px-3 py-2 text-base sm:text-sm font-extrabold tabular-nums text-slate-900 focus:outline-none focus:ring-4 ${
              showMoneylineError && price === null
                ? 'border-red-300 focus:border-red-400 focus:ring-red-100'
                : 'border-slate-200 focus:border-brand-pink focus:ring-brand-pink/10'
            }`}
          />
          {PRESETS.map((p) => (
            <button
              key={p}
              type="button"
              aria-pressed={price === p}
              onClick={() => setMoneyline(formatOdds(p))}
              className={`px-3 py-1.5 rounded-full border text-xs font-bold tabular-nums transition-colors cursor-pointer ${
                price === p ? 'bg-slate-900 border-transparent text-white' : 'bg-white border-slate-200 text-slate-600 hover:bg-slate-50'
              }`}
            >
              {formatOdds(p)}
            </button>
          ))}
        </div>
        <p id="alert-moneyline-help" className={`mt-1.5 text-xs ${showMoneylineError && price === null ? 'text-red-600' : 'text-slate-400'}`}>
          {showMoneylineError && price === null
            ? 'Enter a moneyline of at least 100 either way, like +150 or -120.'
            : '+150 pays 1.5× your stake (underdog); -120 means bet 120 to win 100 (favourite). Higher pays more.'}
        </p>
      </div>

      <div>
        <div className="flex items-baseline justify-between gap-2">
          <span className="text-xs font-bold uppercase tracking-wider text-slate-400">
            Teams · {LEAGUE_LABEL[league]}
          </span>
          <span className="text-xs font-semibold text-slate-400 tabular-nums">{selected.length} selected</span>
        </div>
        <p className="mt-0.5 text-[11px] text-slate-400">Use the Men / Women switch above for the other league.</p>

        {selected.length > 0 && (
          <div className="mt-2 flex flex-wrap gap-1.5">
            {selected.map((id) => (
              <span key={id} className="inline-flex items-center gap-1 rounded-full bg-brand-pink-light pl-2.5 pr-1 py-0.5 text-xs font-semibold text-brand-pink-dark">
                {teamsById.get(id)?.short_name || teamsById.get(id)?.name || id}
                <button
                  type="button"
                  onClick={() => toggle(id)}
                  aria-label={`Remove ${teamsById.get(id)?.name ?? 'team'}`}
                  className="p-0.5 rounded-full hover:bg-white/70 cursor-pointer"
                >
                  <X className="w-3 h-3" aria-hidden />
                </button>
              </span>
            ))}
          </div>
        )}

        <label className="mt-2 flex items-center gap-2 bg-white border border-slate-200 rounded-full px-3.5 py-2 focus-within:border-brand-pink/50 focus-within:ring-2 focus-within:ring-brand-pink/15">
          <Search className="w-4 h-4 text-slate-400" aria-hidden />
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search team or conference"
            aria-label="Search teams"
            className="flex-1 bg-transparent text-base sm:text-sm outline-none placeholder:text-slate-400 min-w-0"
          />
        </label>

        <ul className="mt-2 max-h-72 overflow-y-auto rounded-2xl border border-slate-100 divide-y divide-slate-100" aria-label="Teams">
          {filtered.length === 0 && <li className="px-3 py-6 text-center text-sm text-slate-500">No teams match.</li>}
          {filtered.map((t) => {
            const checked = selected.includes(t.id);
            const current = existing.get(t.id);
            return (
              <li key={t.id}>
                <label className={`flex items-center gap-3 px-3 py-2 cursor-pointer ${checked ? 'bg-brand-pink-light/60' : 'hover:bg-slate-50'}`}>
                  <input
                    type="checkbox"
                    checked={checked}
                    onChange={() => toggle(t.id)}
                    className="w-4 h-4 rounded border-slate-300 accent-brand-pink cursor-pointer shrink-0"
                  />
                  <TeamLogo src={t.logo} name={t.short_name || t.name} size={24} />
                  <span className="min-w-0 flex-1">
                    <span className="block truncate text-sm font-semibold text-slate-900">{t.name}</span>
                    <span className="block truncate text-[11px] text-slate-400">
                      {[t.conference, t.record].filter(Boolean).join(' · ')}
                    </span>
                  </span>
                  {current && (
                    <span className="shrink-0 rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-bold text-slate-600 tabular-nums">
                      Alert {formatOdds(current.min_moneyline)}
                    </span>
                  )}
                </label>
              </li>
            );
          })}
        </ul>
      </div>

      {notice && (
        <p role={notice.tone === 'error' ? 'alert' : 'status'} className={`rounded-xl border px-3 py-2 text-sm ${NOTICE_CLASS[notice.tone]}`}>
          {notice.text}
        </p>
      )}

      <button
        type="submit"
        disabled={submitting || selected.length === 0}
        className="inline-flex items-center justify-center gap-2 rounded-full bg-brand-pink hover:bg-brand-pink-dark disabled:opacity-50 disabled:cursor-not-allowed px-5 py-3 text-sm font-bold text-white shadow-sm transition-colors cursor-pointer"
      >
        {submitting ? <Loader2 className="w-4 h-4 animate-spin" aria-hidden /> : <Bell className="w-4 h-4" aria-hidden />}
        {selected.length > 1 ? `Create ${selected.length} alerts` : 'Create alert'}
        {price !== null && selected.length > 0 && ` at ${formatOdds(price)}`}
      </button>
    </form>
  );
}

/** The team's next game in the current odds, with its best moneyline for that team. */
function nextGame(data: CollegeBasketballData, alert: OddsAlert, now: number) {
  const games = data.leagues[alert.league]?.games ?? [];
  let best: { game: CbbGame; side: 'home' | 'away' } | null = null;
  for (const game of games) {
    if (Date.parse(game.commence_time) <= now) continue;
    const side = game.home.team_id === alert.team_id ? 'home' : game.away.team_id === alert.team_id ? 'away' : null;
    if (side && (!best || game.commence_time < best.game.commence_time)) best = { game, side };
  }
  return best;
}

function AlertList({
  alerts,
  loadError,
  onRetry,
  onDeleted,
  onRestore,
  data,
  now,
}: {
  alerts: OddsAlert[] | null;
  loadError: string;
  onRetry: () => void;
  onDeleted: (id: number) => void;
  onRestore: (alert: OddsAlert) => void;
  data: CollegeBasketballData;
  now: number;
}) {
  const [deleteError, setDeleteError] = useState('');

  const remove = async (alert: OddsAlert) => {
    setDeleteError('');
    onDeleted(alert.id); // optimistic
    try {
      await deleteOddsAlert(alert.id);
    } catch (err) {
      onRestore(alert);
      setDeleteError(errorText(err));
    }
  };

  return (
    <section aria-labelledby="your-alerts" className="bg-white rounded-3xl border border-slate-100 shadow-xs p-4 sm:p-5">
      <div className="flex items-baseline justify-between gap-2">
        <h2 id="your-alerts" className="text-base font-extrabold text-slate-900">
          Your alerts
        </h2>
        {alerts && alerts.length > 0 && <span className="text-xs font-semibold text-slate-400 tabular-nums">{alerts.length}</span>}
      </div>

      {deleteError && <p role="alert" className="mt-2 text-sm text-red-700">{deleteError}</p>}

      {loadError ? (
        <div className="py-8 text-center">
          <p className="text-sm text-red-700">{loadError}</p>
          <button type="button" onClick={onRetry} className="mt-2 text-xs font-bold text-brand-pink hover:text-brand-pink-dark cursor-pointer">
            Try again
          </button>
        </div>
      ) : alerts === null ? (
        <p className="flex items-center justify-center gap-2 py-8 text-sm text-slate-500">
          <Loader2 className="w-4 h-4 animate-spin text-brand-pink" aria-hidden />
          Loading your alerts…
        </p>
      ) : alerts.length === 0 ? (
        <p className="py-8 text-center text-sm text-slate-500">No alerts yet. Pick teams and a price to create one.</p>
      ) : (
        <ul className="mt-2 divide-y divide-slate-100">
          {alerts.map((alert) => {
            const team = data.leagues[alert.league]?.teams.find((t) => t.id === alert.team_id);
            const next = nextGame(data, alert, now);
            const quote = next?.game.best_moneyline[next.side] ?? null;
            const opponent = next ? next.game[next.side === 'home' ? 'away' : 'home'] : null;
            const meets = quote ? priceMeets(quote.price, alert.min_moneyline) : false;
            return (
              <li key={alert.id} className="flex items-start gap-3 py-3">
                <TeamLogo src={team?.logo} name={team?.short_name || alert.team_name} size={32} />
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5">
                    <span className="truncate text-sm font-bold text-slate-900">{alert.team_name}</span>
                    <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide text-slate-500">
                      {LEAGUE_LABEL[alert.league]}
                    </span>
                  </div>
                  <p className="mt-0.5 text-xs text-slate-600">
                    Moneyline <span className="font-extrabold tabular-nums text-slate-900">{formatOdds(alert.min_moneyline)}</span> or better
                  </p>
                  {next && quote ? (
                    <p className="mt-1 flex flex-wrap items-center gap-x-1.5 gap-y-1 text-xs text-slate-500">
                      <span>
                        Next: {next.side === 'home' ? 'vs' : 'at'} {opponent?.short_name || opponent?.name} · {formatDay(next.game.commence_time)} · best{' '}
                        <span className="font-bold tabular-nums text-slate-700">{formatOdds(quote.price)}</span> ({quote.book})
                      </span>
                      <span
                        className={`inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-[10px] font-bold ${
                          meets ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-500'
                        }`}
                      >
                        {meets && <Check className="w-3 h-3" aria-hidden />}
                        {meets ? 'Meets your price' : 'Below your price'}
                      </span>
                    </p>
                  ) : (
                    <p className="mt-1 text-xs text-slate-400">No upcoming game in today&apos;s odds.</p>
                  )}
                  {alert.last_notified_at && (
                    <p className="mt-0.5 text-[11px] text-slate-400">Last emailed {formatDay(alert.last_notified_at)}</p>
                  )}
                </div>
                <button
                  type="button"
                  onClick={() => remove(alert)}
                  aria-label={`Delete alert for ${alert.team_name}`}
                  className="shrink-0 p-2 rounded-full text-slate-400 hover:text-rose-600 hover:bg-rose-50 transition-colors cursor-pointer"
                >
                  <Trash2 className="w-4 h-4" aria-hidden />
                </button>
              </li>
            );
          })}
        </ul>
      )}
    </section>
  );
}
