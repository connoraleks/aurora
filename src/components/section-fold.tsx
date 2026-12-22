"use client";

import { useState } from "react";
import { COLLAPSED_COOKIE, parseCollapsed, serializeCollapsed, toggleCollapsed } from "@/domain/bookcase";
import { cn } from "@/lib/cn";

/** Fold or unfold one section in the cookie, leaving the others as they are (another tab may have changed them). */
function remember(cookie: string, storedKey: string, collapsed: boolean) {
  const current = document.cookie
    .split("; ")
    .find((c) => c.startsWith(`${cookie}=`))
    ?.slice(cookie.length + 1);
  const next = serializeCollapsed(toggleCollapsed(parseCollapsed(current), storedKey, collapsed));
  document.cookie = `${cookie}=${next}; path=/; max-age=${60 * 60 * 24 * 400}; samesite=lax`;
}

/**
 * A Library section's heading and books. When `foldable`, the heading is a button that folds
 * the section shut to just its title and count, remembered on this device (a cookie, so the
 * page arrives folded). A folded status or year section still takes dropped books: its box
 * stays the drop target. A profile's folds go in their own cookie (`store`), with the
 * owner's short id in front of the key. Matches the iPhone app (BookcaseSectionsView).
 */
export function SectionFold({
  sectionKey,
  title,
  count,
  countMuted,
  foldable,
  initiallyCollapsed,
  store,
  menu,
  children,
}: {
  sectionKey: string;
  title: string;
  /** "12 books", or a series summary. */
  count: string;
  countMuted?: boolean;
  foldable: boolean;
  initiallyCollapsed: boolean;
  /** Where the fold is remembered: your Library's cookie unless a profile passes its own. */
  store?: { cookie: string; prefix: string };
  /** A menu at the end of the heading: a custom shelf's own (not on a section that folds). */
  menu?: React.ReactNode;
  children: React.ReactNode;
}) {
  const [collapsed, setCollapsed] = useState(foldable && initiallyCollapsed);
  const bodyId = `shelf-${sectionKey}-books`;
  const headingId = `shelf-${sectionKey}`;
  const countText = <span className={cn("text-sm", countMuted ? "text-ink-muted" : "text-ink-faint")}>{count}</span>;

  return (
    <>
      {foldable ? (
        <header className="border-b border-line pb-2">
          <h2 id={headingId} className="font-display text-2xl font-semibold tracking-tight">
            <button
              type="button"
              aria-expanded={!collapsed}
              aria-controls={bodyId}
              onClick={() => {
                setCollapsed(!collapsed);
                remember(store?.cookie ?? COLLAPSED_COOKIE, `${store?.prefix ?? ""}${sectionKey}`, !collapsed);
              }}
              className="group flex w-full items-baseline justify-between gap-3 text-left"
            >
              <span className="flex items-baseline gap-2">
                {title}
                <svg
                  aria-hidden
                  viewBox="0 0 20 20"
                  className={cn(
                    "size-4 shrink-0 self-center text-ink-faint transition-transform duration-200 group-hover:text-ink",
                    collapsed && "-rotate-90",
                  )}
                >
                  <path
                    d="M5 7.5 10 12.5 15 7.5"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="2"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  />
                </svg>
              </span>
              <span className="font-sans font-normal tracking-normal">{countText}</span>
            </button>
          </h2>
        </header>
      ) : (
        <header className={cn("flex justify-between gap-3 border-b border-line pb-2", menu ? "items-center" : "items-baseline")}>
          <h2 id={headingId} className="min-w-0 font-display text-2xl font-semibold tracking-tight">
            {title}
          </h2>
          <span className="flex shrink-0 items-center gap-2">
            {countText}
            {menu}
          </span>
        </header>
      )}
      <div id={bodyId} hidden={collapsed}>
        {children}
      </div>
    </>
  );
}
