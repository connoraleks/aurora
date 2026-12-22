"use client";

import Link from "next/link";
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
import { menuHeading, menuItem } from "@/components/ui/menu";
import { cn } from "@/lib/cn";

export { menuHeading, menuItem };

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
      ariaLabel={`Arrange by ${ARRANGE_LABELS[shown.by].toLowerCase()}${shown.stackSeries ? ", series stacked" : ""}`}
      buttonClassName={cn(
        "glass inline-flex h-9 items-center gap-1.5 rounded-full border border-line px-3.5 text-sm font-medium text-ink transition-colors hover:border-line-strong",
        pending && "opacity-70",
      )}
      label={
        <>
          {/* On a phone an icon stands for the word, so the tools fit one row. */}
          <svg aria-hidden viewBox="0 0 20 20" className="size-4 text-ink-faint min-[520px]:hidden" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <path d="M6 4v12m0 0-3-3m3 3 3-3M14 16V4m0 0-3 3m3-3 3 3" />
          </svg>
          <span className="hidden text-ink-faint min-[520px]:inline">Arrange</span>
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
      <BookcaseLookLink />
    </Popover>
  );
}

/**
 * The last row of the Arrange menus (your Library and "How others see it"): the boards your
 * books stand on and the keepsakes set out among them, in Customize your page.
 */
export function BookcaseLookLink() {
  return (
    <div className="mt-1 border-t border-line pt-1">
      <Link href="/profile/customize#shelf-look" className={menuItem}>
        <span className="flex flex-col">
          <span>Bookcase look</span>
          <span className="text-xs text-ink-faint">Shelf style and keepsakes</span>
        </span>
        <svg aria-hidden viewBox="0 0 20 20" className="size-4 text-ink-faint" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
          <path d="m8 5 5 5-5 5" />
        </svg>
      </Link>
    </div>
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
