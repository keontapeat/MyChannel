// 🔥 MyChannel home — clean YouTube-style feed.
// Server Component wrapper — no 'use client' needed here since this file
// contains no state, effects, or browser APIs. HomeFeed carries its own
// 'use client' boundary for the interactive chip/filter state.
// Thin sidebar + top nav (via MainLayout) + sticky category chips + spacious
// rounded-thumbnail grid, matching youtube.com/. See components/home/HomeFeed.tsx.
// (The previous marketing landing lives in components/home/LandingHome.tsx.)

import HomeFeed from '@/components/home/HomeFeed';

export default function HomePage() {
  return <HomeFeed />;
}
