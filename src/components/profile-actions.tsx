import { cn } from "@/lib/cn";

/**
 * The buttons of a profile, a club or an author, inside its header card. On a phone they are one slim row along the
 * bottom of the card, edge to edge, in equal parts; beside the name there's room for small
 * pills instead. Each child is a control with `profileActionClasses`, or a form around one.
 */
export function ProfileActionRow({ children }: { children: React.ReactNode }) {
  return (
    // The row reaches the card's edges, over its padding; the card clips its corners. The focus
    // ring of the first and last part follows them (28 px less the card's border).
    <div className="-mx-card -mb-card grid auto-cols-fr grid-flow-col divide-x divide-line border-t border-line sm:mx-0 sm:mb-0 sm:flex sm:flex-wrap sm:justify-end sm:gap-2 sm:divide-x-0 sm:self-start sm:border-t-0 [&>:first-child]:rounded-bl-[27px] [&>:last-child]:rounded-br-[27px] [&>form>button]:rounded-[inherit]">
      {children}
    </div>
  );
}

/**
 * One part of the row on a phone; a small pill from 640 px. `iconAbove`: a row of three is too
 * narrow on a phone for a word beside its icon, so the word goes under it. `lead`: the one thing
 * to do on this page (add them, accept them), filled once it is a pill.
 */
export function profileActionClasses({ iconAbove = false, lead = false }: { iconAbove?: boolean; lead?: boolean } = {}) {
  return cn(
    "flex w-full min-w-0 items-center justify-center font-semibold transition-colors select-none hover:bg-surface-sunken active:bg-surface-sunken",
    iconAbove ? "min-h-14 flex-col gap-1 px-1 py-2 text-center text-[13px] leading-tight sm:min-h-0 sm:flex-row sm:gap-2 sm:py-0 sm:text-sm" : "h-12 gap-2 text-sm",
    // The card clips what hangs outside it, so the focus ring sits inside the row.
    "-outline-offset-4 sm:outline-offset-2",
    "sm:h-8 sm:w-auto sm:rounded-full! sm:border sm:px-3.5 sm:whitespace-nowrap",
    lead
      ? "text-ink sm:border-transparent sm:bg-primary sm:text-primary-ink sm:hover:bg-primary-hover"
      : "text-ink sm:border-line sm:bg-surface sm:hover:border-line-strong",
  );
}

export function ActionIcon({ children }: { children: React.ReactNode }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className="size-[18px] shrink-0" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      {children}
    </svg>
  );
}
