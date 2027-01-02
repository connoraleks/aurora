"use client";

import { useSearchParams } from "next/navigation";
import { useRef, type KeyboardEvent, type ReactNode } from "react";
import { CLUB_TABS, CLUB_TAB_WORDS, clubTab, type ClubTab } from "@/domain/club-tabs";
import { cn } from "@/lib/cn";

/**
 * A club's page in three tabs (src/domain/club-tabs.ts). Which one is open is in the address, so
 * coming back from a book or a meeting lands on the same one, and all three came with the page, so
 * a tap shows the next at once. They stay under the top bar while the page scrolls; on a wide
 * screen they start inside the header's card, beside the club's name. `waits`: what waits for you
 * on Reading, a count on it while you're on another.
 */
export function ClubTabs({ waits, panels }: { waits: number; panels: Record<ClubTab, ReactNode> }) {
  const open = clubTab(useSearchParams().get("tab"));
  const row = useRef<HTMLDivElement>(null);

  const show = (tab: ClubTab) => {
    const url = new URL(window.location.href);
    if (tab === "reading") url.searchParams.delete("tab");
    else url.searchParams.set("tab", tab);
    window.history.replaceState(null, "", url);
    // Further down the page than the tabs: the next tab starts at its top.
    const top = row.current?.parentElement?.getBoundingClientRect().top ?? 0;
    const bar = row.current ? parseFloat(getComputedStyle(row.current).top) : 0;
    if (top < bar) window.scrollBy({ top: top - bar, behavior: "instant" });
  };

  const onKeyDown = (e: KeyboardEvent) => {
    const at = CLUB_TABS.findIndex((t) => t.id === open);
    const to = { ArrowRight: at + 1, ArrowLeft: at - 1, Home: 0, End: CLUB_TABS.length - 1 }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    const next = CLUB_TABS[(to + CLUB_TABS.length) % CLUB_TABS.length];
    show(next.id);
    row.current?.querySelector<HTMLElement>(`#club-tab-${next.id}`)?.focus();
  };

  return (
    <div className="flex flex-col gap-4 sm:gap-6 md:-mt-24 md:gap-10.5">
      <div
        ref={row}
        role="tablist"
        aria-label={CLUB_TAB_WORDS.tabs}
        onKeyDown={onKeyDown}
        className="sticky top-20 z-[9] grid grid-cols-3 rounded-full border border-line bg-bg/80 p-1 backdrop-blur-xl md:mr-card md:w-80 md:self-end"
      >
        {CLUB_TABS.map((t) => {
          const count = t.id === "reading" && open !== "reading" ? waits : 0;
          return (
            <button
              key={t.id}
              id={`club-tab-${t.id}`}
              type="button"
              role="tab"
              aria-selected={open === t.id}
              aria-controls={`club-panel-${t.id}`}
              tabIndex={open === t.id ? 0 : -1}
              onClick={() => show(t.id)}
              className={cn(
                "flex min-h-11 items-center justify-center gap-1.5 rounded-full px-2 text-sm font-semibold transition-colors",
                open === t.id ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
              )}
            >
              {t.label}
              {count > 0 && (
                <span className="rounded-full bg-accent px-1.5 text-[11px] leading-4.5 font-semibold text-accent-ink tabular-nums">
                  {count > 99 ? "99+" : count}
                  <span className="sr-only"> new</span>
                </span>
              )}
            </button>
          );
        })}
      </div>
      {CLUB_TABS.map((t) => (
        <div key={t.id} id={`club-panel-${t.id}`} role="tabpanel" aria-labelledby={`club-tab-${t.id}`} hidden={open !== t.id}>
          {panels[t.id]}
        </div>
      ))}
    </div>
  );
}
