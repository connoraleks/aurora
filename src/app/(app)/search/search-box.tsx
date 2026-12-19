"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, useSyncExternalStore, useTransition } from "react";
import { SearchIcon } from "@/components/search-link";
import { SectionCard } from "@/components/ui/section-card";
import { rememberSearch, type SearchScope } from "@/domain/search";

const KEY = "bw.recentSearches";
const listeners = new Set<() => void>();
const NONE: string[] = [];

function readRecent(): string[] {
  try {
    const list = JSON.parse(localStorage.getItem(KEY) ?? "[]");
    return Array.isArray(list) ? list.filter((s): s is string => typeof s === "string").slice(0, 8) : [];
  } catch {
    return [];
  }
}

let cached: { raw: string | null; list: string[] } = { raw: null, list: [] };
function snapshot(): string[] {
  const raw = typeof localStorage === "undefined" ? null : localStorage.getItem(KEY);
  if (raw !== cached.raw) cached = { raw, list: readRecent() };
  return cached.list;
}

function writeRecent(list: string[]) {
  try {
    if (list.length) localStorage.setItem(KEY, JSON.stringify(list));
    else localStorage.removeItem(KEY);
  } catch {}
  listeners.forEach((l) => l());
}

/** Remembers a search on this browser only (it never leaves the device). */
export function remember(q: string) {
  writeRecent(rememberSearch(readRecent(), q));
}

function useRecent(): string[] {
  return useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    snapshot,
    () => NONE,
  );
}

const pathFor = (q: string, scope: SearchScope) => {
  const p = new URLSearchParams();
  if (q.trim()) p.set("q", q.trim());
  if (scope !== "all") p.set("type", scope);
  const s = p.toString();
  return s ? `/search?${s}` : "/search";
};

/**
 * The search box. What you type goes into the address (so Back and a reload keep it) a
 * moment after you stop, and the page below answers. Opening a result remembers the search.
 */
export function SearchBox({ initial, scope }: { initial: string; scope: SearchScope }) {
  const router = useRouter();
  const [value, setValue] = useState(initial);
  const [pending, start] = useTransition();
  const input = useRef<HTMLInputElement>(null);
  const latest = useRef(value);
  useEffect(() => {
    latest.current = value;
  }, [value]);

  useEffect(() => {
    if (value.trim() === initial) return;
    const timer = setTimeout(() => start(() => router.replace(pathFor(value, scope), { scroll: false })), 250);
    return () => clearTimeout(timer);
  }, [value, initial, scope, router]);

  // A tap on any result (a link or button inside the results) counts as using the search.
  useEffect(() => {
    const onClick = (e: MouseEvent) => {
      const target = e.target as Element | null;
      if (target?.closest("[data-search-results] a, [data-search-results] button")) remember(latest.current);
    };
    document.addEventListener("click", onClick, true);
    return () => document.removeEventListener("click", onClick, true);
  }, []);

  // A recent search tapped below, or the header box on another page, changes the address.
  // (Not while it's what you typed: that would eat a trailing space mid-word.)
  useEffect(() => {
    if (initial !== latest.current.trim()) setValue(initial);
  }, [initial]);

  return (
    <form
      role="search"
      onSubmit={(e) => {
        e.preventDefault();
        remember(value);
        input.current?.blur();
        start(() => router.replace(pathFor(value, scope), { scroll: false }));
      }}
      className="glass relative flex items-center rounded-2xl border border-field-edge"
    >
      <SearchIcon className="pointer-events-none absolute left-4 size-5 text-ink-faint" />
      <input
        ref={input}
        type="search"
        name="q"
        value={value}
        onChange={(e) => setValue(e.target.value)}
        placeholder="Books, authors, comics, people, clubs"
        aria-label="Search books, authors, comics, people and clubs"
        autoFocus={!initial}
        autoComplete="off"
        enterKeyHint="search"
        className="h-14 w-full rounded-2xl border-0 bg-transparent pr-4 pl-12 text-[17px] text-ink placeholder:text-ink-faint"
      />
      {pending && <span className="sr-only">Searching…</span>}
    </form>
  );
}

/** Searches made on this browser, newest first, with a way to clear them. */
export function RecentSearches() {
  const recent = useRecent();
  if (recent.length === 0) return null;
  return (
    <SectionCard title="Recent" aside={
      <button type="button" onClick={() => writeRecent([])} className="tap-target text-sm text-ink-muted hover:text-ink">
        Clear
      </button>
    }>
      <ul className="-my-1 flex flex-wrap gap-2">
        {recent.map((q) => (
          <li key={q}>
            <Link href={pathFor(q, "all")} replace className="glass tap-target inline-flex rounded-full px-3.5 py-1.5 text-sm hover:text-accent">
              {q}
            </Link>
          </li>
        ))}
      </ul>
    </SectionCard>
  );
}
