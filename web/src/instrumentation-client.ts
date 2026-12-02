// Runs in the browser before the app hydrates (Next.js instrumentation-client convention).
import { startTracker } from '@/lib/analytics/tracker';

try {
  startTracker();
} catch {
  // Analytics must never stop the site from loading.
}
