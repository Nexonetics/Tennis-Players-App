'use client';

import React, { useState } from 'react';
import Link from 'next/link';
import Image from 'next/image';
import { Home, Trophy, Search, ArrowLeftRight, BadgeDollarSign, CircleDot, Shield, Medal, GraduationCap, ChevronDown, Activity } from 'lucide-react';
import { SportsSearchLogo } from '../ui/SportsSearchLogo';
import { getAssetUrl } from '@/lib/getAssetUrl';
import { isActivePath } from '@/lib/nav';
import { useActiveRoutePath } from '@/hooks/useActiveRoutePath';
import { useSports } from '@/context/SportsContext';

interface NavItem {
  id: string;
  label: string;
  href: string;
  icon: React.ElementType;
  title?: string;
}

const navItems: NavItem[] = [
  { id: 'home', label: 'Home', href: '/', icon: Home },
  { id: 'rankings', label: 'Rankings', href: '/rankings', icon: Trophy },
  { id: 'search', label: 'Search', href: '/search', icon: Search },
  { id: 'compare', label: 'Compare', href: '/compare', icon: ArrowLeftRight },
];

/** Listed under the "Betting Odds" group. */
const oddsItems: NavItem[] = [
  { id: 'college-basketball', label: 'College', href: '/college-basketball', icon: GraduationCap, title: 'College Basketball odds' },
  { id: 'nba', label: 'NBA', href: '/nba', icon: CircleDot, title: 'NBA odds' },
  { id: 'nfl', label: 'NFL', href: '/nfl', icon: Shield, title: 'NFL odds' },
  { id: 'tennis-odds', label: 'Tennis', href: '/tennis-odds', icon: Medal, title: 'Tennis odds' },
  { id: 'kalshi-tennis', label: 'Kalshi Tennis', href: '/kalshi-tennis', icon: Activity, title: 'Every Kalshi tennis match' },
];

function NavLink({ item, href, isActive, nested = false }: { item: NavItem; href: string; isActive: boolean; nested?: boolean }) {
  const Icon = item.icon;
  return (
    <Link
      href={href}
      title={item.title ?? item.label}
      aria-current={isActive ? 'page' : undefined}
      className={`group relative flex items-center justify-center lg:justify-start gap-3.5 px-0 rounded-2xl font-medium transition-all duration-200 cursor-pointer ${
        nested ? 'lg:px-3 h-10 text-sm' : 'lg:px-4 h-12 text-[0.95rem]'
      } ${
        isActive
          ? 'bg-[#FDF2F4] text-[#FA2E72] font-semibold shadow-xs'
          : 'text-slate-500 hover:text-slate-900 hover:bg-slate-50'
      }`}
    >
      {/* Active marker */}
      <span
        className={`absolute left-0 top-1/2 -translate-y-1/2 h-6 w-1 rounded-r-full bg-[#FA2E72] transition-opacity lg:hidden ${
          isActive ? 'opacity-100' : 'opacity-0'
        }`}
      />
      <Icon
        className={`w-5 h-5 shrink-0 transition-colors ${
          isActive ? 'text-[#FA2E72]' : 'text-slate-400 group-hover:text-slate-600'
        }`}
        strokeWidth={isActive ? 2.3 : 1.8}
      />
      <span className="hidden lg:inline">{item.label}</span>
    </Link>
  );
}

/**
 * Desktop navigation. Icon-only rail on tablets / small laptops (md), full
 * sidebar with labels from lg up.
 */
export const Sidebar: React.FC = () => {
  const activePath = useActiveRoutePath();
  const { getNavHref } = useSports();
  const [oddsOpen, setOddsOpen] = useState(true);
  const oddsActive = oddsItems.some((item) => isActivePath(activePath, item.href));

  return (
    <aside className="hidden md:flex relative w-20 lg:w-60 min-h-screen bg-white border-r border-slate-100 flex-col justify-between shrink-0 select-none overflow-hidden">
      {/* Top section with logo and navigation */}
      <div className="z-10 pt-6 px-3 lg:px-6">
        <Link href="/" aria-label="SportsSearch home" className="flex justify-center lg:justify-start mb-8 rounded-xl">
          <SportsSearchLogo collapsible />
        </Link>

        <nav aria-label="Main navigation" className="flex flex-col gap-1.5">
          {navItems.map((item) => (
            <NavLink key={item.id} item={item} href={getNavHref(item.href)} isActive={isActivePath(activePath, item.href)} />
          ))}

          <button
            type="button"
            onClick={() => setOddsOpen((open) => !open)}
            aria-expanded={oddsOpen}
            aria-controls="nav-betting-odds"
            title="Betting Odds"
            className={`group flex items-center justify-center lg:justify-start gap-3.5 px-0 lg:pl-4 lg:pr-3 h-12 rounded-2xl text-[0.95rem] font-medium transition-all duration-200 cursor-pointer hover:bg-slate-50 ${
              oddsActive && !oddsOpen ? 'text-[#FA2E72] font-semibold' : 'text-slate-500 hover:text-slate-900'
            }`}
          >
            <BadgeDollarSign
              className={`w-5 h-5 shrink-0 transition-colors ${
                oddsActive ? 'text-[#FA2E72]' : 'text-slate-400 group-hover:text-slate-600'
              }`}
              strokeWidth={oddsActive ? 2.3 : 1.8}
            />
            <span className="hidden lg:inline flex-1 text-left whitespace-nowrap">Betting Odds</span>
            <ChevronDown className={`hidden lg:block w-4 h-4 text-slate-400 transition-transform ${oddsOpen ? '' : '-rotate-90'}`} />
          </button>
          {oddsOpen && (
            <div id="nav-betting-odds" className="flex flex-col gap-1 lg:ml-6 lg:pl-2 lg:border-l lg:border-slate-100">
              {oddsItems.map((item) => (
                <NavLink key={item.id} item={item} href={getNavHref(item.href)} isActive={isActivePath(activePath, item.href)} nested />
              ))}
            </div>
          )}
        </nav>
      </div>

      {/* Bottom silhouette watermark decoration */}
      <div className="relative w-full h-80 pointer-events-none mt-auto hidden lg:[@media(min-height:880px)]:block">
        <div className="absolute -bottom-6 -left-6 w-72 h-88 opacity-80">
          <Image
            src={getAssetUrl('/images/tennis-player-silhouette.svg')}
            alt=""
            fill
            className="object-contain object-bottom-left"
            loading="eager"
          />
        </div>
      </div>
    </aside>
  );
};
