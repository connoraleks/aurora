/**
 * Marks requests that were started ahead of the code that reads them, so a page asks the
 * database for several things side by side instead of one round after another. For a loader
 * wrapped in React's `cache`, calling it again later returns the same request.
 *
 * A request that fails early is not lost: the error is thrown where its result is awaited.
 * Without this, Node reports the failure as unhandled before anything has read it.
 */
export function preload(...requests: Promise<unknown>[]): void {
  for (const request of requests) request.catch(() => {});
}
