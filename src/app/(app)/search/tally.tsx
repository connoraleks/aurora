"use client";

import Link from "next/link";
import { byHandHref } from "@/domain/search";
import { createContext, useCallback, useContext, useEffect, useState, type ReactNode } from "react";

type Found = "loading" | "some" | "none";

const TallyContext = createContext<(name: string, found: Found | null) => void>(() => {});

/**
 * Search's sections answer at different speeds (your library at once, the catalogs a moment
 * later), and an empty one hides itself. This keeps count, so that when every section has
 * answered with nothing the page says so once, instead of showing a blank space.
 * `settled` is how many results the sections that answered with the page already have.
 * Only the All view says it (`sayNothing`): a narrowed view has one section with its own words.
 */
export function SearchTally({ q, settled, sayNothing, children }: { q: string; settled: number; sayNothing: boolean; children: ReactNode }) {
  const [sections, setSections] = useState<Record<string, Found>>({});
  const report = useCallback((name: string, found: Found | null) => {
    setSections((prev) => {
      if (found === null) {
        if (!(name in prev)) return prev;
        const rest = { ...prev };
        delete rest[name];
        return rest;
      }
      return prev[name] === found ? prev : { ...prev, [name]: found };
    });
  }, []);
  const states = Object.values(sections);
  const nothing = sayNothing && settled === 0 && states.every((s) => s === "none");
  return (
    <TallyContext.Provider value={report}>
      {children}
      {nothing && (
        <p className="text-sm text-ink-muted" aria-live="polite">
          Nothing matches <span className="font-medium text-ink">“{q}”</span>. Try fewer words, or{" "}
          <Link href={byHandHref(q)} className="underline underline-offset-2 hover:text-ink">
            add a book by hand
          </Link>
          .
        </p>
      )}
    </TallyContext.Provider>
  );
}

/** A section tells the page what it found (and takes its word back when it leaves the page). */
export function useTally(name: string, found: Found) {
  const report = useContext(TallyContext);
  useEffect(() => {
    report(name, found);
  }, [report, name, found]);
  useEffect(() => () => report(name, null), [report, name]);
}
