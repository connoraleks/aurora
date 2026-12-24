import { BookPageLoadingHeader } from "@/components/cover-morph";

/**
 * The book page while it loads, laid out as the page is: the cover and title where they will
 * be, so a cover tapped on the page before has somewhere to grow into at once
 * (components/cover-morph.tsx), then the cards.
 */
export default function Loading() {
  return (
    <div role="status" aria-label="Loading">
      {/* The row of Share and More buttons. */}
      <div className="mb-3 h-8" />
      <div className="flex flex-col gap-5 lg:flex-row lg:items-start lg:gap-8">
        <div className="flex flex-col gap-4 lg:w-[23.5rem] lg:shrink-0">
          <BookPageLoadingHeader />
          <div className="h-48 animate-pulse rounded-2xl bg-surface-sunken motion-reduce:animate-none" />
        </div>
        <div className="flex min-w-0 flex-1 animate-pulse flex-col gap-4 motion-reduce:animate-none">
          <div className="h-40 rounded-2xl bg-surface-sunken" />
          <div className="h-36 rounded-2xl bg-surface-sunken" />
        </div>
      </div>
    </div>
  );
}
