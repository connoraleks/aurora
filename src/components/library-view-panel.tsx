"use client";

import Link from "next/link";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useOptimistic, useTransition } from "react";
import { useLibrary } from "@/components/library-dnd";
import { ChipGroup } from "@/components/ui/chip-group";
import { menuChip, menuHeading, menuItem } from "@/components/ui/menu";
import { Forward, SwitchKnob } from "@/components/ui/menu-icons";
import type { BookcaseView } from "@/domain/bookcase";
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

/** What each view is called, and its little picture. */
const VIEWS: { view: BookcaseView; label: string; icon: string }[] = [
  { view: "covers", label: "Covers", icon: "M4 4h5v5H4zM11 4h5v5h-5zM4 11h5v5H4zM11 11h5v5h-5z" },
  {
    view: "spines",
    label: "Spines",
    icon: "M4 4.5h2.5v11H4zM8.5 3h2.5v12.5H8.5zM13 5.5l2.4-.6 2.6 10-2.4.6zM2.5 15.5h15",
  },
  { view: "list", label: "List", icon: "M4 5.5h12M4 10h12M4 14.5h12" },
];

/**
 * The View half of the Library's options: how the books look. Covers, spines or a list; which shelves your
 * Library is cut into (Group by) and the order inside each (Sort by); each series as one
 * stack; the boards and keepsakes; and picking several books. A shelf opened on its own, or
 * someone's profile, shows only the rows that apply to it. Which books show is Filter's job.
 * Matches the iPhone Library's options sheet.
 */
export function LibraryViewPanel({
  view,
  viewHrefs,
  arrangement,
  sorts,
  look = false,
  select = false,
  note,
}: {
  view: BookcaseView;
  viewHrefs: Record<BookcaseView, string>;
  /** Your whole Library: how it's grouped and sorted. The choice is kept in a cookie on this device, so the page arrives arranged. */
  arrangement?: LibraryArrangement;
  /** One shelf opened on its own: its sorts, each a link. */
  sorts?: { label: string; href: string; on: boolean }[];
  /** Your own bookcase: a way to its boards and keepsakes. */
  look?: boolean;
  /** Your own Library: pick several books to move, shelve, stack or remove. */
  select?: boolean;
  /** Someone's profile: how they arranged it ("Grouped by year"). */
  note?: string;
}) {
  const router = useRouter();
  const pathname = usePathname();
  const params = useSearchParams();
  const lib = useLibrary();
  const [pending, start] = useTransition();
  const [shown, setShown] = useOptimistic(arrangement);

  function choose(change: Partial<LibraryArrangement>) {
    if (!shown) return;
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

  const orders = shown ? ordersFor(shown.by) : [];
  return (
    <div className={cn("flex flex-col gap-0.5 transition-opacity", pending && "opacity-70")}>
      <div role="group" aria-label="Show as">
        <p className={menuHeading}>Show as</p>
        <div className="mx-1.5 mb-1 grid grid-cols-3 rounded-full border border-line bg-surface-sunken/60 p-0.5">
          {VIEWS.map((v) => (
            <Link
              key={v.view}
              role="menuitemradio"
              aria-checked={view === v.view}
              href={viewHrefs[v.view]}
              scroll={false}
              className={cn(
                "inline-flex min-h-10 items-center justify-center gap-1.5 rounded-full text-sm font-medium transition-colors sm:min-h-8",
                view === v.view ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              <svg
                aria-hidden
                viewBox="0 0 20 20"
                className="size-4"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinecap="round"
                strokeLinejoin="round"
              >
                <path d={v.icon} />
              </svg>
              {v.label}
            </Link>
          ))}
        </div>
      </div>
      {shown && (
        <>
          <ChipGroup label="Group by">
            {ARRANGEMENTS.map((by) => (
              <button
                key={by}
                type="button"
                role="menuitemradio"
                aria-checked={shown.by === by}
                onClick={() => choose({ by })}
                className={menuChip(shown.by === by)}
              >
                {ARRANGE_LABELS[by]}
              </button>
            ))}
          </ChipGroup>
          <ChipGroup label="Sort by">
            {orders.length === 0 ? (
              <p className="px-1.5 pb-1 text-sm text-ink-muted">Each series is in reading order.</p>
            ) : (
              orders.map((order) => (
                <button
                  key={order}
                  type="button"
                  role="menuitemradio"
                  aria-checked={shown.order === order}
                  onClick={() => choose({ order })}
                  className={menuChip(shown.order === order)}
                >
                  {INSIDE_ORDER_LABELS[order]}
                </button>
              ))
            )}
          </ChipGroup>
        </>
      )}
      {sorts && (
        <ChipGroup label="Sort by">
          {sorts.map((s) => (
            <Link
              key={s.label}
              role="menuitemradio"
              aria-checked={s.on}
              href={s.href}
              scroll={false}
              className={menuChip(s.on)}
            >
              {s.label}
            </Link>
          ))}
        </ChipGroup>
      )}
      {shown && (
        <div className="mt-1 border-t border-line pt-1">
          <button
            type="button"
            role="menuitemcheckbox"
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
      )}
      {look && <BookcaseLookLink />}
      {select && lib && (
        <div className="mt-1 border-t border-line pt-1">
          <button
            type="button"
            role="menuitem"
            data-menu-close
            onClick={() => lib.setSelecting(true)}
            className={menuItem}
          >
            <span className="flex flex-col">
              <span>Select books</span>
              <span className="text-xs text-ink-faint">Move, shelve or stack several at once</span>
            </span>
            <Forward />
          </button>
        </div>
      )}
      {note && <p className="px-3 pt-1 pb-2 text-sm text-ink-muted">{note}</p>}
    </div>
  );
}

/**
 * A row of the menus of your own bookcase (View, and "How others see it"): the boards your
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
        <Forward />
      </Link>
    </div>
  );
}
