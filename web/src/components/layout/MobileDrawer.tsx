'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import Image from 'next/image';
import { X, Trophy, Search, ArrowLeftRight, Home, BadgeDollarSign, CircleDot, Shield, Medal, GraduationCap, ChevronDown, Activity } from 'lucide-react';
import { SportsSearchLogo } from '../ui/SportsSearchLogo';
import { sportCategories } from '@/data/dummyData';
import { getAssetUrl } from '@/lib/getAssetUrl';
import { useSports } from '@/context/SportsContext';
import { useOverlay } from '@/hooks/useOverlay';
import { useActiveRoutePath } from '@/hooks/useActiveRoutePath';
import { isActivePath } from '@/lib/nav';

interface MobileDrawerProps {
  isOpen: boolean;
  onClose: () => void;
}

export const MobileDrawer: React.FC<MobileDrawerProps> = ({ isOpen, onClose }) => {
  const activePath = useActiveRoutePath();
  const { getNavHref } = useSports();
  const [oddsOpen, setOddsOpen] = useState(true);

  // Lock background scrolling and close on Escape while open
  useOverlay(isOpen, onClose);

  if (!isOpen) return null;

  const navItems = [
    { id: 'home', label: 'Home Dashboard', href: '/', icon: Home },
    { id: 'rankings', label: 'World Rankings', href: '/rankings', icon: Trophy },
    { id: 'search', label: 'Search Athletes', href: '/search', icon: Search },
    { id: 'compare', label: 'Compare Players', href: '/compare', icon: ArrowLeftRight },
  ];
  const oddsItems = [
    { id: 'college-basketball', label: 'College Basketball', href: '/college-basketball', icon: GraduationCap },
    { id: 'nba', label: 'NBA', href: '/nba', icon: CircleDot },
    { id: 'nfl', label: 'NFL', href: '/nfl', icon: Shield },
    { id: 'tennis-odds', label: 'Tennis', href: '/tennis-odds', icon: Medal },
    { id: 'kalshi-tennis', label: 'Kalshi Tennis', href: '/kalshi-tennis', icon: Activity },
  ];
  const oddsActive = oddsItems.some((item) => isActivePath(activePath, item.href));

  const renderLink = (item: (typeof navItems)[number], nested = false) => {
    const Icon = item.icon;
    const isActive = isActivePath(activePath, item.href);
    return (
      <Link
        key={item.id}
        href={getNavHref(item.href)}
        onClick={onClose}
        aria-current={isActive ? 'page' : undefined}
        className={`flex items-center gap-3.5 rounded-2xl text-sm font-semibold transition-all cursor-pointer active:scale-[0.98] ${
          nested ? 'px-3 py-2.5' : 'px-4 py-3'
        } ${isActive ? 'bg-[#FDF2F4] text-[#FA2E72]' : 'text-slate-600 hover:bg-slate-50 hover:text-slate-900'}`}
      >
        <Icon className={`w-5 h-5 ${isActive ? 'text-[#FA2E72]' : 'text-slate-400'}`} />
        <span>{item.label}</span>
      </Link>
    );
  };

  return (
    <div className="fixed inset-0 z-50 md:hidden flex" role="dialog" aria-modal="true" aria-label="Navigation menu">
      {/* Backdrop */}
      <div
        className="fixed inset-0 bg-slate-950/50 backdrop-blur-xs animate-fade-in"
        onClick={onClose}
      />

      {/* Slide-out Panel */}
      <div className="relative w-[85%] max-w-xs bg-white h-full flex flex-col justify-between shadow-2xl z-10 overflow-y-auto overscroll-contain animate-slide-in-left pt-[env(safe-area-inset-top)] pb-[env(safe-area-inset-bottom)]">
        {/* Top Header */}
        <div className="px-5 py-4 border-b border-slate-100 flex items-center justify-between">
          <Link href="/" onClick={onClose}>
            <SportsSearchLogo />
          </Link>
          <button
            onClick={onClose}
            className="p-2.5 -mr-1 rounded-full hover:bg-slate-100 active:bg-slate-100 text-slate-500 hover:text-slate-800 transition-colors cursor-pointer"
            aria-label="Close Navigation Menu"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {/* Navigation Section */}
        <div className="p-5 flex flex-col gap-6 flex-1">
          {/* Main Links */}
          <div className="flex flex-col gap-2">
            <span className="text-[11px] font-bold uppercase tracking-wider text-slate-400 px-3">
              Navigation
            </span>
            {navItems.map((item) => renderLink(item))}
            <button
              type="button"
              onClick={() => setOddsOpen((open) => !open)}
              aria-expanded={oddsOpen}
              aria-controls="drawer-betting-odds"
              className={`flex items-center gap-3.5 px-4 py-3 rounded-2xl text-sm font-semibold transition-all cursor-pointer hover:bg-slate-50 ${
                oddsActive && !oddsOpen ? 'text-[#FA2E72]' : 'text-slate-600 hover:text-slate-900'
              }`}
            >
              <BadgeDollarSign className={`w-5 h-5 ${oddsActive ? 'text-[#FA2E72]' : 'text-slate-400'}`} />
              <span className="flex-1 text-left">Betting Odds</span>
              <ChevronDown className={`w-4 h-4 text-slate-400 transition-transform ${oddsOpen ? '' : '-rotate-90'}`} />
            </button>
            {oddsOpen && (
              <div id="drawer-betting-odds" className="flex flex-col gap-1 ml-6 pl-2 border-l border-slate-100">
                {oddsItems.map((item) => renderLink(item, true))}
              </div>
            )}
          </div>

          {/* Quick Sports Categories */}
          <div className="flex flex-col gap-2">
            <span className="text-[11px] font-bold uppercase tracking-wider text-slate-400 px-3">
              Featured Sports
            </span>
            <div className="grid grid-cols-2 gap-2">
              {sportCategories.map((sport) => (
                <Link
                  key={sport.id}
                  href={`/rankings?sport=${encodeURIComponent(sport.title)}`}
                  onClick={onClose}
                  className="p-3 bg-slate-50 hover:bg-pink-50/70 active:bg-pink-50/70 border border-slate-100 rounded-2xl flex flex-col gap-1 transition-colors cursor-pointer"
                >
                  <span className="text-xs font-bold text-slate-800">
                    {sport.title}
                  </span>
                  <span className="text-[11px] text-slate-500 font-medium truncate">
                    {sport.id === 'football' || sport.id === 'basketball' ? 'Teams • Rankings' : 'Players • Rankings'}
                  </span>
                </Link>
              ))}
            </div>
          </div>
        </div>

        {/* Silhouette decoration */}
        <div className="relative w-full h-36 pointer-events-none mt-auto opacity-30">
          <Image
            src={getAssetUrl('/images/tennis-player-silhouette.svg')}
            alt="Tennis Player Illustration"
            fill
            className="object-contain object-bottom-left"
          />
        </div>
      </div>
    </div>
  );
};
