'use client';

import React, { useId, useState } from 'react';
import Link from 'next/link';
import { ArrowRight, Eye, EyeOff, Loader2 } from 'lucide-react';
import { SportsSearchLogo } from '@/components/ui/SportsSearchLogo';

export const isValidEmail = (value: string) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value.trim());

const BallOutline: React.FC<{ className?: string }> = ({ className }) => (
  <svg viewBox="0 0 100 100" fill="none" stroke="currentColor" strokeWidth="4" strokeLinecap="round" className={className} aria-hidden>
    <circle cx="50" cy="50" r="46" />
    <path d="M 22 13 C 42 32, 42 68, 22 87" />
    <path d="M 78 13 C 58 32, 58 68, 78 87" />
  </svg>
);

export const AuthCard: React.FC<{
  title: React.ReactNode;
  subtitle: string;
  footer: React.ReactNode;
  children: React.ReactNode;
}> = ({ title, subtitle, footer, children }) => (
  <main className="relative h-dvh overflow-y-auto overflow-x-hidden bg-[#F8FAFC]">
    <div aria-hidden className="pointer-events-none fixed -top-40 -left-40 w-[28rem] h-[28rem] rounded-full bg-[#FA2E72]/10 blur-3xl" />
    <div aria-hidden className="pointer-events-none fixed -bottom-40 -right-40 w-[28rem] h-[28rem] rounded-full bg-[#FA2E72]/10 blur-3xl" />

    <div className="relative min-h-full flex items-center justify-center px-4 py-10">
      <div className="relative w-full max-w-md overflow-hidden rounded-3xl bg-white border border-slate-100 shadow-[0_20px_60px_-15px_rgba(15,23,42,0.18)] px-6 py-10 sm:px-10 animate-slide-up">
        <div aria-hidden className="pointer-events-none absolute -top-24 -left-24 w-64 h-64 rounded-full bg-gradient-to-br from-[#FDF2F4] to-transparent" />
        <BallOutline className="pointer-events-none absolute -right-12 top-20 w-36 h-36 text-[#FA2E72]/10" />
        <BallOutline className="pointer-events-none absolute -left-6 bottom-16 w-12 h-12 text-[#FA2E72]/10" />

        <div className="relative">
          <Link href="/" aria-label="SportsSearch home" className="flex w-fit mx-auto rounded-xl">
            <SportsSearchLogo className="scale-125 my-1" />
          </Link>
          <h1 className="mt-8 text-center text-3xl sm:text-4xl font-extrabold tracking-tight text-[#0F172A]">{title}</h1>
          <p className="mt-2 text-center text-slate-500">{subtitle}</p>
          <div className="mt-8">{children}</div>
          <p className="mt-8 text-center text-sm text-slate-600">{footer}</p>
        </div>
      </div>
    </div>
  </main>
);

type AuthFieldProps = Omit<React.InputHTMLAttributes<HTMLInputElement>, 'className' | 'id' | 'placeholder'> & {
  label: string;
  icon: React.ComponentType<{ className?: string; 'aria-hidden'?: boolean }>;
  error?: string;
};

export const AuthField: React.FC<AuthFieldProps> = ({ label, icon: Icon, error, type = 'text', ...inputProps }) => {
  const id = useId();
  const errorId = `${id}-error`;
  const [visible, setVisible] = useState(false);
  const isPassword = type === 'password';

  return (
    <div>
      <label htmlFor={id} className="sr-only">{label}</label>
      <div className="relative">
        <Icon className="absolute left-4 top-1/2 -translate-y-1/2 w-5 h-5 text-slate-400 pointer-events-none" aria-hidden />
        <input
          {...inputProps}
          id={id}
          type={isPassword && visible ? 'text' : type}
          placeholder={label}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? errorId : undefined}
          className={`w-full h-13 rounded-xl border bg-white pl-12 ${isPassword ? 'pr-12' : 'pr-4'} text-[15px] text-[#0F172A] placeholder:text-slate-400 transition-[border-color,box-shadow] focus:outline-none focus:ring-4 ${
            error
              ? 'border-red-300 focus:border-red-400 focus:ring-red-100'
              : 'border-slate-200 hover:border-slate-300 focus:border-[#FA2E72] focus:ring-[#FA2E72]/10'
          }`}
        />
        {isPassword && (
          <button
            type="button"
            onClick={() => setVisible((v) => !v)}
            aria-label={visible ? 'Hide password' : 'Show password'}
            aria-pressed={visible}
            className="absolute right-2.5 top-1/2 -translate-y-1/2 p-2 rounded-lg text-slate-400 hover:text-slate-600 transition-colors"
          >
            {visible ? <Eye className="w-5 h-5" aria-hidden /> : <EyeOff className="w-5 h-5" aria-hidden />}
          </button>
        )}
      </div>
      {error && <p id={errorId} className="mt-1.5 pl-1 text-sm text-red-600">{error}</p>}
    </div>
  );
};

/** `loading`: the request is in flight; the button is disabled and shows a spinner. */
export const SubmitButton: React.FC<{ children: React.ReactNode; loading?: boolean }> = ({ children, loading = false }) => (
  <button
    type="submit"
    disabled={loading}
    aria-busy={loading || undefined}
    className="group mt-2 w-full h-13 rounded-full bg-[#FA2E72] hover:bg-[#E02263] active:scale-[0.99] disabled:opacity-70 disabled:cursor-wait disabled:active:scale-100 text-white text-base font-semibold flex items-center justify-center gap-2 shadow-lg shadow-[#FA2E72]/25 transition-[background-color,transform]"
  >
    {children}
    {loading ? (
      <Loader2 className="w-5 h-5 animate-spin" aria-hidden />
    ) : (
      <ArrowRight className="w-5 h-5 transition-transform group-hover:translate-x-0.5" aria-hidden />
    )}
  </button>
);

export const FormMessage: React.FC<{ children: React.ReactNode; tone?: 'info' | 'error' }> = ({ children, tone = 'info' }) =>
  tone === 'error' ? (
    <p role="alert" className="rounded-xl bg-red-50 border border-red-200 px-4 py-3 text-sm text-red-700">
      {children}
    </p>
  ) : (
    <p role="status" className="rounded-xl bg-[#FDF2F4] border border-[#FA2E72]/15 px-4 py-3 text-sm text-[#BE185D]">
      {children}
    </p>
  );
