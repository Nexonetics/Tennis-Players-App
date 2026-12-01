import React from 'react';
import { HeroBanner } from '@/components/home/HeroBanner';
import { SportsGrid } from '@/components/home/SportsGrid';
import { QuickTools } from '@/components/home/QuickTools';
import { LiveScoresPanel } from '@/components/home/LiveScoresPanel';

/**
 * From xl up the live scores panel sits in a right-hand column beside the page
 * content, matching its height and scrolling internally. Below xl it stacks
 * after the sports grid.
 */
export default function Home() {
  return (
    <div className="grid grid-cols-1 xl:grid-cols-[minmax(0,1fr)_21rem] 2xl:grid-cols-[minmax(0,1fr)_23rem] gap-5 sm:gap-6 w-full max-w-6xl xl:max-w-[88rem] mx-auto pb-8">
      <div className="min-w-0 xl:col-start-1">
        <HeroBanner />
      </div>
      <div className="min-w-0 xl:col-start-1">
        <SportsGrid />
      </div>
      <aside aria-label="Live scores" className="min-w-0 xl:col-start-2 xl:row-start-1 xl:row-span-3 xl:relative xl:min-h-[30rem]">
        <LiveScoresPanel className="xl:absolute xl:inset-0" />
      </aside>
      <div className="min-w-0 xl:col-start-1">
        <QuickTools />
      </div>
    </div>
  );
}
