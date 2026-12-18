/**
 * When Social (Friends and Clubs) reloads on its own: each time it comes into view and when
 * the app or browser tab comes back to the front, unless it loaded moments ago, so flipping
 * between tabs doesn't refetch every time. Pull to refresh (iPhone) always reloads. Same rule
 * as the iPhone app (ios/Aurora/Domain/Freshness.swift).
 */
export const SOCIAL_RELOAD_GAP_MS = 10_000;

/** True when a page last loaded at `lastLoaded` (ms) should load again at `now`. */
export function needsReload(lastLoaded: number | null | undefined, now: number, gapMs = SOCIAL_RELOAD_GAP_MS): boolean {
  if (lastLoaded == null) return true;
  return now - lastLoaded >= gapMs;
}

/**
 * A new count arrived (a friend request, an invite, a duel): reload what's showing, but only
 * when the count went up. Opening Friends marks its count read, and that drop shouldn't
 * reload the page it came from.
 */
export function countRose(previous: number | null | undefined, next: number): boolean {
  return previous != null && next > previous;
}
