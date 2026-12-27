import type { ReactNode } from "react";
import { SectionCard } from "@/components/ui/section-card";
import { cn } from "@/lib/cn";
import { OpenWhenLinked } from "./open-when-linked";

/** Line icons for the rows, drawn on a 24 px grid. */
export const MORE_ICON = {
  quotes: "M6 16c2-1 3-2.5 3-5H6V7h5v4c0 3.5-1.5 5.5-4 6.5zM14 16c2-1 3-2.5 3-5h-3V7h5v4c0 3.5-1.5 5.5-4 6.5z",
  highlights: "M5 20h14M14 4l4 4-8.5 8.5h-4v-4z",
  friends: "M9 11a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3.5 19c.5-3 2.7-4.5 5.5-4.5s5 1.5 5.5 4.5M16 11a2.5 2.5 0 1 0 0-5M17 14.7c2 .4 3.2 1.8 3.5 4.3",
  shelves: "M4 19h16M6 19V6h3v13M10.5 19V8h3v11M15 19l-1-11 3-.3 1 11.3",
  tags: "M3.5 12V4.5h7.5l9.5 9.5-7.5 7.5zM7.75 8.75h.01",
  chapters: "M9 7h11M9 12h11M9 17h11M4.5 7h.01M4.5 12h.01M4.5 17h.01",
  shield: "M12 3l7 3v5c0 4.5-3 8-7 10-4-2-7-5.5-7-10V6z",
  lock: "M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3",
  copy: "M6 8h12l1 12H5zM9 8V6a3 3 0 0 1 6 0v2",
  finish: "M6 21V4h12l-3 4.5 3 4.5H6",
  // A book in an open hand: the lending shelf.
  lend: "M9 3h9v9H9zM9 9.5h9M3 14.5h2.5v6H3zM5.5 15.5h3l3 1.5h2.5a1.5 1.5 0 0 1 0 3h-3M14.7 17.2l3.6-1.9a1.5 1.5 0 0 1 1.5 2.6L15 20.8H9l-3.5-1",
  log: "M12 20a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM12 8v4.5l3 2",
} as const;

function RowIcon({ d }: { d: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className="size-5 shrink-0 text-ink-muted" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d={d} />
    </svg>
  );
}

/** The arrow at the end of a row or line that unfolds; it turns down while open. */
export function FoldArrow({ className }: { className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className={cn("size-4 shrink-0 text-ink-faint transition-transform motion-reduce:transition-none", className)} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <path d="M9 6l6 6-6 6" />
    </svg>
  );
}

/**
 * "More": everything about your copy that you reach for once in a while (quotes, your highlights, friends, shelves,
 * tags, chapters, lending your copy, the spoiler shield, where to get it, your reading log), one row each, so the page
 * stays short. Same as BookMoreCard in the iPhone app.
 */
export function MoreList({ children }: { children: ReactNode }) {
  return (
    <SectionCard id="more" title="More">
      <div className="-my-2 flex flex-col divide-y divide-line">{children}</div>
    </SectionCard>
  );
}

/** A row that unfolds in place. `value` is the short answer most visits need ("2 saved"). */
export function MoreRow({ id, icon, label, value, children }: { id: string; icon: string; label: string; value?: ReactNode; children: ReactNode }) {
  return (
    <details id={id} className="group/more scroll-mt-24">
      <summary className="flex min-h-12 cursor-pointer list-none items-center gap-3 py-2 text-sm [&::-webkit-details-marker]:hidden">
        <RowIcon d={icon} />
        <span className="shrink-0 font-medium text-ink">{label}</span>
        <span className="ml-auto min-w-0 truncate text-ink-faint">{value}</span>
        <FoldArrow className="group-open/more:rotate-90" />
      </summary>
      <OpenWhenLinked id={id} />
      <div className="flex flex-col gap-3 pt-1 pb-4">{children}</div>
    </details>
  );
}

/** A row with its own control at the end (a switch-like button) and nothing to unfold. */
export function MoreControlRow({ icon, label, note, children }: { icon: string; label: string; note?: string; children: ReactNode }) {
  return (
    <div className="flex min-h-12 items-center gap-3 py-2 text-sm">
      <RowIcon d={icon} />
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="font-medium text-ink">{label}</span>
        {note && <span className="text-xs text-ink-faint">{note}</span>}
      </span>
      {children}
    </div>
  );
}

/** Holds a row's place while its content loads, so the list doesn't jump. */
export function MoreRowLoading({ icon, label }: { icon: string; label: string }) {
  return (
    <div aria-busy="true" className="flex min-h-12 items-center gap-3 py-2 text-sm">
      <RowIcon d={icon} />
      <span className="font-medium text-ink">{label}</span>
    </div>
  );
}
