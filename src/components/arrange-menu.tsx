"use client";

import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useOptimistic, useTransition } from "react";
import { Popover } from "@/components/ui/popover";
import {
  ARRANGE_COOKIE,
  ARRANGE_LABELS,
  ARRANGEMENTS,
  INSIDE_ORDER_LABELS,
  normalizeArrangement,
  ordersFor,
  serializeArrangement,
  type LibraryArrangement,
} from "@/domain/arrangement";
import { cn } from "@/lib/cn";

export const menuHeading = "px-3 pt-2 pb-1 text-xs font-medium uppercase tracking-wide text-ink-faint";
export const menuItem =
  "flex min-h-11 w-full items-center justify-between gap-3 rounded-xl px-3 py-2 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 sm:min-h-9";

/**
 * "Arrange" in your Library: which shelves the bookcase is cut into, whether each series
 * shows as one stack, and the order inside a shelf. The choice is kept in a cookie on this
 * device, so the page arrives arranged. Matches the iPhone Library's Arrange menu.
 */
export function ArrangeMenu({ arrangement }: { arrangement: LibraryArrangement }) {
  const router = useRouter();
  const pathname = usePathname();
  const params = useSearchParams();
  const [pending, start] = useTransition();
  const [shown, setShown] = useOptimistic(arrangement);
  const orders = ordersFor(shown.by);

  function choose(change: Partial<LibraryArrangement>) {
    const next = normalizeArrangement({ ...shown, ...change });
    start(() => {
      setShown(next);
      document.cookie = `${ARRANGE_COOKIE}=${serializeArrangement(next)}; path=/; max-age=${60 * 60 * 24 * 400}; samesite=lax`;
      // An old link's ?sort= would keep winning over the choice just made.
      if (params.has("sort")) {
        const rest = new URLSearchParams(params);
        rest.delete("sort");
        const query = rest.toString();
        router.replace(query ? `${pathname}?${query}` : pathname, { scroll: false });
      } else {
        router.refresh();
      }
    });
  }

  return (
    <Popover
      align="left"
      closeOnSubmit={false}
      panelClassName="w-[280px]"
      buttonClassName={cn(
        "glass inline-flex h-9 items-center gap-1.5 rounded-full border border-line px-3.5 text-sm font-medium text-ink transition-colors hover:border-line-strong",
        pending && "opacity-70",
      )}
      label={
        <>
          <span className="text-ink-faint">Arrange</span>
          {ARRANGE_LABELS[shown.by]}
          {shown.stackSeries && <span className="text-ink-faint">· stacked</span>}
          <Chevron />
        </>
      }
    >
      <div role="group" aria-label="Arrange by">
        <p className={menuHeading}>Arrange by</p>
        {ARRANGEMENTS.map((by) => (
          <button key={by} type="button" role="menuitemradio" aria-checked={shown.by === by} onClick={() => choose({ by })} className={menuItem}>
            {ARRANGE_LABELS[by]}
            {shown.by === by && <Check />}
          </button>
        ))}
      </div>
      <div className="mt-1 border-t border-line pt-1">
        <button
          type="button"
          role="switch"
          aria-checked={shown.stackSeries}
          onClick={() => choose({ stackSeries: !shown.stackSeries })}
          className={menuItem}
        >
          <span className="flex flex-col">
            <span>Stack series</span>
            <span className="text-xs text-ink-faint">Each series shows as one stack</span>
          </span>
          <SwitchKnob on={shown.stackSeries} />
        </button>
      </div>
      <div role="group" aria-label="Order inside" className="mt-1 border-t border-line pt-1">
        <p className={menuHeading}>Order inside</p>
        {orders.length === 0 ? (
          <p className="px-3 pb-2 text-sm text-ink-muted">Each series is in reading order.</p>
        ) : (
          orders.map((order) => (
            <button
              key={order}
              type="button"
              role="menuitemradio"
              aria-checked={shown.order === order}
              onClick={() => choose({ order })}
              className={menuItem}
            >
              {INSIDE_ORDER_LABELS[order]}
              {shown.order === order && <Check />}
            </button>
          ))
        )}
      </div>
    </Popover>
  );
}

/** The knob of a row that is a switch (the row itself is the button). */
export function SwitchKnob({ on }: { on: boolean }) {
  return (
    <span
      aria-hidden
      className={cn(
        "relative h-6 w-10 shrink-0 rounded-full transition-colors",
        on ? "bg-primary" : "bg-surface-sunken ring-1 ring-inset ring-line-strong",
      )}
    >
      <span className={cn("absolute top-0.5 size-5 rounded-full transition-[left]", on ? "left-[18px] bg-primary-ink" : "left-0.5 bg-ink-muted")} />
    </span>
  );
}

export function Check() {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-4 shrink-0 text-accent" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
      <path d="M4.5 10.5 8.5 14.5 15.5 6" />
    </svg>
  );
}

export function Chevron() {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-3.5 shrink-0 text-ink-faint" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <path d="M5 7.5 10 12.5 15 7.5" />
    </svg>
  );
}
