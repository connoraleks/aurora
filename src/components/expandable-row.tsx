"use client";

import Link from "next/link";
import { useState } from "react";
import { cn } from "@/lib/cn";

const headerLink = "-mr-2 shrink-0 rounded-full px-2 py-1 text-sm font-semibold text-accent hover:underline";

/**
 * A suggestion row: a sideways strip of the first few cards, or every card as a grid after
 * "See all". The strip stops at the page's edge, so it never runs under the iPhone Duo's
 * side status column when the website is open there.
 */
export function ExpandableRow({
  id,
  title,
  note,
  count,
  preview,
  more,
  children,
}: {
  id: string;
  title: string;
  note: string | null;
  count: number;
  preview: number;
  /** The page this row is a taste of, in place of "See all". */
  more?: { href: string; label: string };
  children: React.ReactNode;
}) {
  const [all, setAll] = useState(false);
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      {/* On the title's own line, and its words end on the page edge (the padding is only for the hover and touch area). */}
      <div className="flex items-baseline gap-3">
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <h2 id={id} className="font-display text-xl font-semibold text-ink">
            {title}
          </h2>
          {note && <p className="truncate text-sm text-ink-faint">{note}</p>}
        </div>
        {more && (
          <Link href={more.href} className={headerLink}>
            {more.label}
          </Link>
        )}
        {!more && count > preview && (
          <button
            type="button"
            onClick={() => setAll((v) => !v)}
            aria-expanded={all}
            aria-controls={`${id}-items`}
            className={headerLink}
          >
            {all ? "Show less" : `See all ${count}`}
          </button>
        )}
      </div>
      <div
        id={`${id}-items`}
        className={cn(
          all
            ? "grid grid-cols-[repeat(auto-fill,minmax(8.5rem,1fr))] gap-x-4 gap-y-6 [&>*]:w-auto"
            : "flex snap-x gap-4 overflow-x-auto pb-2 [scrollbar-width:thin]",
          // A literal class, so Tailwind generates it: the preview is ROW_PREVIEW (8) cards.
          !all && !more && count > preview && "[&>*:nth-child(n+9)]:hidden",
        )}
      >
        {children}
      </div>
    </section>
  );
}
