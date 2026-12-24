"use client";

import Link from "next/link";
import { createContext, useContext, useEffect, useMemo, useState } from "react";
import { BookCover } from "@/components/ui/book-cover";
import { Input } from "@/components/ui/field";
import type { SpaceBook } from "@/domain/profile-space";
import { cn } from "@/lib/cn";

/** Which step of Customize is open (one at a time), shared by the steps wherever they're defined. */
const OpenStep = createContext<{ open: string | null; toggle: (id: string) => void }>({ open: null, toggle: () => {} });

/** One step as the whole page, already open and without its row: the page's own title names it. */
const OnlyStep = createContext(false);

export function SingleStep({ children }: { children: React.ReactNode }) {
  return <OnlyStep.Provider value={true}>{children}</OnlyStep.Provider>;
}

/** Links to a part of a step ("Change" on your page's theme book) open its step and go to it. */
const STEP_OF: Record<string, string> = { "theme-book": "theme", "featured-review": "featured", "featured-shelf": "featured" };

/**
 * The list of steps. Customize used to lay every picker out down one page, ten screens long
 * on a phone; now each step is a row that says what's chosen and opens its picker under it.
 * A link to a step (`/profile/customize#top8`) arrives with it open.
 */
export function StepList({ children }: { children: React.ReactNode }) {
  // `at` is what to bring into view: the step, or the part of it a link asked for.
  const [{ open, at }, setOpen] = useState<{ open: string | null; at: string | null }>({ open: null, at: null });
  useEffect(() => {
    const fromLink = () => {
      const id = decodeURIComponent(window.location.hash.slice(1));
      if (id) setOpen({ open: STEP_OF[id] ?? id, at: id });
    };
    fromLink();
    window.addEventListener("hashchange", fromLink);
    return () => window.removeEventListener("hashchange", fromLink);
  }, []);
  // Closing the step above moves this one; bring its title back under the top bar if it left.
  useEffect(() => {
    if (!at) return;
    const el = document.getElementById(at);
    if (!el) return;
    const top = el.getBoundingClientRect().top;
    if (top < 88 || top > window.innerHeight - 160) el.scrollIntoView({ block: "start" });
  }, [at]);
  const value = useMemo(() => ({ open, toggle: (id: string) => setOpen((now) => (now.open === id ? { open: null, at: null } : { open: id, at: id })) }), [open]);
  return (
    <OpenStep.Provider value={value}>
      <div className="flex flex-col gap-2">{children}</div>
    </OpenStep.Provider>
  );
}

/**
 * One step of the Customize your page screen: a row with its title and what's chosen now
 * (`value`), opening to its hint and picker.
 */
export function Section({ id, title, hint, value, children }: { id: string; title: string; hint?: string; value?: React.ReactNode; children: React.ReactNode }) {
  const { open, toggle } = useContext(OpenStep);
  const isOpen = open === id;
  if (useContext(OnlyStep)) {
    return (
      <section id={id} aria-label={title} className="glass flex flex-col gap-4 rounded-3xl p-5 sm:p-6">
        {hint && <p className="text-sm text-ink-muted">{hint}</p>}
        {children}
      </section>
    );
  }
  return (
    <section id={id} aria-labelledby={`${id}-title`} className="glass scroll-mt-24 rounded-3xl">
      <h2 id={`${id}-title`}>
        <button
          type="button"
          aria-expanded={isOpen}
          aria-controls={`${id}-step`}
          onClick={() => toggle(id)}
          className="flex min-h-14 w-full items-center gap-3 px-5 py-3 text-left sm:px-6"
        >
          <span className="font-display shrink-0 text-lg font-semibold tracking-tight text-ink">{title}</span>
          <span className="ml-auto min-w-0 truncate text-sm font-normal text-ink-muted">{isOpen ? "" : value}</span>
          <svg aria-hidden viewBox="0 0 20 20" className={`size-4 shrink-0 text-ink-faint transition-transform ${isOpen ? "rotate-90" : ""}`} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
            <path d="M7.5 4.5 13 10l-5.5 5.5" />
          </svg>
        </button>
      </h2>
      {isOpen && (
        <div id={`${id}-step`} className="flex flex-col gap-4 px-5 pb-5 sm:px-6 sm:pb-6">
          {hint && <p className="text-sm text-ink-muted">{hint}</p>}
          {children}
        </div>
      )}
    </section>
  );
}

/** One of the things a step holds, when it holds more than one: its title, hint and picker. */
export function Part({ id, title, hint, children }: { id: string; title: string; hint: string; children: React.ReactNode }) {
  return (
    <section id={id} aria-labelledby={`${id}-title`} className="flex scroll-mt-24 flex-col gap-3 border-t border-line pt-5 first:border-t-0 first:pt-0">
      <div className="flex flex-col gap-1">
        <h3 id={`${id}-title`} className="font-medium text-ink">
          {title}
        </h3>
        <p className="text-sm text-ink-muted">{hint}</p>
      </div>
      {children}
    </section>
  );
}

/** One of a grid of choices: a swatch over its name, outlined when it's the one picked. */
export function Choice({ selected, onClick, children }: { selected: boolean; onClick: () => void; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={selected}
      onClick={onClick}
      className={cn(
        "flex min-h-11 flex-col items-center gap-1.5 rounded-xl border p-2 text-xs transition-colors",
        selected ? "border-ink text-ink" : "border-line text-ink-muted hover:text-ink",
      )}
    >
      {children}
    </button>
  );
}

/** Books from your library, filtered as you type, to add to the Top 8 or pick as theme book. */
export function LibraryPicker({
  library,
  exclude,
  onPick,
  label,
  action = "Add",
  placeholder = "Search your library",
  empty,
}: {
  library: SpaceBook[];
  exclude: Set<string>;
  onPick: (b: SpaceBook) => void;
  label: string;
  /** The word on each row's button. */
  action?: string;
  placeholder?: string;
  /** What to say when there's nothing to pick from (default: add books to your Library). */
  empty?: React.ReactNode;
}) {
  const [q, setQ] = useState("");
  const shown = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return library
      .filter((b) => !exclude.has(b.id))
      .filter((b) => !needle || b.title.toLowerCase().includes(needle) || b.authors.some((a) => a.toLowerCase().includes(needle)))
      .slice(0, 12);
  }, [library, exclude, q]);
  if (library.length === 0) {
    if (empty) return <p className="text-sm text-ink-muted">{empty}</p>;
    return (
      <p className="text-sm text-ink-muted">
        Books you add to your <Link href="/shelf" className="font-medium text-ink underline-offset-2 hover:underline">Library</Link> show up here to pick from.
      </p>
    );
  }
  return (
    <div className="flex flex-col gap-2">
      <Input value={q} onChange={(e) => setQ(e.target.value)} placeholder={placeholder} aria-label={label} />
      <ul className="flex flex-col gap-1">
        {shown.map((b) => (
          <li key={b.id}>
            <button type="button" onClick={() => onPick(b)} className="flex min-h-11 w-full items-center gap-3 rounded-xl px-2 py-1.5 text-left hover:bg-surface-sunken">
              <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-8" />
              <span className="min-w-0 flex-1">
                <span className="block truncate text-sm font-medium text-ink">{b.title}</span>
                {b.authors.length > 0 && <span className="block truncate text-xs text-ink-muted">{b.authors.join(", ")}</span>}
              </span>
              <span className="text-sm font-medium text-ink">{action}</span>
            </button>
          </li>
        ))}
        {shown.length === 0 && <li className="px-2 text-sm text-ink-muted">No matches.</li>}
      </ul>
    </div>
  );
}

