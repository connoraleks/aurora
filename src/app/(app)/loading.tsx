/**
 * Shown the moment you tap a link while the next screen loads on the server, so taps feel
 * instant instead of doing nothing for a beat. It also lets links prefetch: Next.js only
 * prefetches dynamic pages up to their nearest loading boundary.
 */
export default function Loading() {
  return (
    <div role="status" aria-label="Loading" className="flex animate-pulse flex-col gap-8 motion-reduce:animate-none">
      <div className="flex flex-col gap-4">
        <div className="h-3 w-32 rounded-full bg-surface-sunken" />
        <div className="h-10 w-3/4 max-w-md rounded-xl bg-surface-sunken" />
      </div>
      <div className="h-40 rounded-2xl bg-surface-sunken" />
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        <div className="h-28 rounded-2xl bg-surface-sunken" />
        <div className="h-28 rounded-2xl bg-surface-sunken" />
      </div>
    </div>
  );
}
