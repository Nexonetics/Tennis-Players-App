'use client';

import React from 'react';
import { Sport, GenderCategory, getCategoryOptions } from '@/lib/sports';

interface CategoryToggleProps {
  sport: Sport;
  value: GenderCategory;
  onChange: (gender: GenderCategory) => void;
  className?: string;
}

/** Category switcher (ATP/WTA for Tennis, Men/Women for all other sports). */
export function CategoryToggle({ sport, value, onChange, className = '' }: CategoryToggleProps) {
  const options = getCategoryOptions(sport);

  return (
    <div
      className={`flex bg-white rounded-full p-1 border border-slate-200 shadow-xs justify-center ${className}`.trim()}
      role="group"
      aria-label="Category"
    >
      {options.map((cat) => (
        <button
          key={cat.value}
          type="button"
          aria-pressed={value === cat.value}
          onClick={() => onChange(cat.value)}
          className={`flex-1 sm:flex-none px-4 sm:px-6 py-2 rounded-full text-xs font-bold transition-all cursor-pointer text-center whitespace-nowrap ${
            value === cat.value ? 'bg-[#E02263] text-white shadow-sm' : 'text-slate-600 hover:bg-slate-50'
          }`}
        >
          {cat.label}
        </button>
      ))}
    </div>
  );
}
