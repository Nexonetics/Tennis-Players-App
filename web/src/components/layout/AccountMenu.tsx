'use client';

import React, { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { ChevronDown, LogIn, LogOut } from 'lucide-react';
import { logout, useAuth, verifySession } from '@/lib/auth';

/** Header control: a Login link when signed out; the user's name with a Log out menu when signed in. */
export const AccountMenu: React.FC = () => {
  const { user, ready } = useAuth();
  const [open, setOpen] = useState(false);
  const containerRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    void verifySession();
  }, []);

  useEffect(() => {
    if (!open) return;
    const onPointer = (e: MouseEvent) => {
      if (!containerRef.current?.contains(e.target as Node)) setOpen(false);
    };
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', onPointer);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onPointer);
      document.removeEventListener('keydown', onKey);
    };
  }, [open]);

  // Holds the space while hydrating, so a signed-in user never sees "Login" flash.
  if (!ready) return <div className="h-10 w-10 md:w-24 shrink-0" aria-hidden />;

  if (!user) {
    return (
      <Link
        href="/login"
        className="shrink-0 inline-flex items-center gap-1.5 rounded-full border border-pink-200 bg-white px-3.5 py-2 text-xs font-bold text-brand-pink-dark shadow-xs hover:bg-pink-50/60 transition-colors"
      >
        <LogIn className="w-3.5 h-3.5" aria-hidden />
        Login
      </Link>
    );
  }

  const initial = user.name.trim().charAt(0).toUpperCase() || '?';

  return (
    <div ref={containerRef} className="relative shrink-0">
      <button
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-label={`Account: ${user.name}`}
        onClick={() => setOpen((v) => !v)}
        className="flex items-center gap-2 rounded-full p-1 md:pr-3 hover:bg-white active:bg-slate-100 transition-colors cursor-pointer"
      >
        <span className="w-8 h-8 rounded-full bg-brand-pink text-white text-sm font-bold flex items-center justify-center" aria-hidden>
          {initial}
        </span>
        <span className="hidden md:inline max-w-36 truncate text-sm font-semibold text-slate-700">{user.name}</span>
        <ChevronDown
          className={`hidden md:block w-4 h-4 text-slate-400 transition-transform ${open ? 'rotate-180' : ''}`}
          aria-hidden
        />
      </button>

      {open && (
        <div
          role="menu"
          className="absolute right-0 top-full mt-2 w-64 rounded-2xl bg-white border border-slate-200 shadow-xl p-1.5 z-50 animate-pop-in"
        >
          <div className="px-3 py-2.5">
            <p className="text-sm font-bold text-slate-900 truncate">{user.name}</p>
            <p className="text-xs text-slate-500 truncate">{user.email}</p>
          </div>
          <div className="h-px bg-slate-100 my-1" />
          <button
            type="button"
            role="menuitem"
            onClick={() => {
              setOpen(false);
              void logout();
            }}
            className="w-full flex items-center gap-2.5 rounded-xl px-3 py-2.5 text-sm font-semibold text-slate-700 hover:bg-slate-50 cursor-pointer"
          >
            <LogOut className="w-4 h-4 text-slate-400" aria-hidden />
            Log out
          </button>
        </div>
      )}
    </div>
  );
};
