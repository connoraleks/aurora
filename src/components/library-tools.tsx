"use client";

import { useRef, useState } from "react";
import { cn } from "@/lib/cn";

/**
 * The Library's one row of tools: Arrange at one end; search, filter and view at the other.
 * On a phone the search box waits behind a magnifier, as in the iPhone app, so the row stays
 * one line and the books start sooner. On wider screens the box sits in the row. It is open
 * from the start while a search is on.
 */
export function LibraryTools({
  lead,
  searchBox,
  searching,
  children,
}: {
  /** What sits at the start of the row (Arrange, or the way back out of a stack). */
  lead: React.ReactNode;
  /** The search form, when this bookcase can be searched. */
  searchBox?: React.ReactNode;
  /** A search is on: the box stays open. */
  searching?: boolean;
  children: React.ReactNode;
}) {
  const [opened, setOpened] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  const open = opened || !!searching;

  return (
    <div className="flex flex-wrap items-center gap-x-2 gap-y-3 text-sm">
      {lead}
      {searchBox && (
        <div ref={box} className={cn("order-last basis-full sm:order-none sm:max-w-sm sm:grow sm:basis-48", !open && "hidden sm:block")}>
          {searchBox}
        </div>
      )}
      <div className="ml-auto flex flex-wrap items-center justify-end gap-2">
        {searchBox && (
          <button
            type="button"
            aria-label="Search your books"
            aria-expanded={open}
            // With a search on, the box stays: "Clear" under it ends the search.
            onClick={() => {
              const next = !open || !!searching;
              setOpened(next);
              if (next) requestAnimationFrame(() => box.current?.querySelector("input")?.focus());
            }}
            className={cn(
              "tap-target grid size-9 place-items-center rounded-full border transition-colors sm:hidden",
              open ? "border-transparent bg-primary text-primary-ink" : "glass border-line text-ink-muted hover:text-ink",
            )}
          >
            <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
              <circle cx="9" cy="9" r="5.5" />
              <path d="m13.5 13.5 3.5 3.5" />
            </svg>
          </button>
        )}
        {children}
      </div>
    </div>
  );
}
