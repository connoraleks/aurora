"use client";

import { useEffect, useState } from "react";
import type { Author } from "@/domain/author-search";
import type { BookCandidate } from "@/domain/book-search";
import type { FreeBook } from "@/domain/club-library";
import type { ComicIssue, ComicSeries } from "@/domain/comics";
import type { SeriesResult } from "@/domain/series-search";

/** What each catalog answers with. */
interface Answers {
  books: { results: BookCandidate[] };
  comics: { series: ComicSeries[]; issues: ComicIssue[] };
  authors: { results: Author[] };
  series: { results: SeriesResult[] };
  /** Books with a free edition, for a club's library. */
  free: { results: FreeBook[] };
}

const ADDRESS: Record<keyof Answers, string> = {
  books: "books/search",
  comics: "comics/search",
  authors: "authors/search",
  series: "series/search",
  free: "books/free",
};

interface Search<T> {
  /** "idle" while there are too few letters to search for. The answer before stays until the next one is in. */
  status: "idle" | "loading" | "error" | "done";
  /** The latest answer, or null before the first one. */
  found: T | null;
  /** The words `found` answers in full, or that failed; any others are still on their way. */
  settled: string;
  /** What the server said was wrong, if it said. */
  error: string | null;
}

const IDLE: Search<never> = { status: "idle", found: null, settled: "", error: null };

/**
 * Search as you type, for every box that looks in a catalog (books, comics, authors, series or free books): it asks
 * once you pause for `waitMs`, stops asking when you type on, and forgets the answer when the box
 * is cleared. With `instant`, books show the matches from our own list while the full catalog
 * answers. `club` is whose library the free books are for.
 */
export function useCatalogSearch<K extends keyof Answers>(
  catalog: K,
  text: string,
  { waitMs, minLetters = 2, instant = false, club }: { waitMs: number; minLetters?: number; instant?: boolean; club?: string },
): Search<Answers[K]> {
  const [search, setSearch] = useState<Search<Answers[K]>>(IDLE);
  const q = text.trim();
  const asks = q.length >= minLetters;
  if (!asks && search !== IDLE) setSearch(IDLE);

  useEffect(() => {
    if (!asks) return;
    const controller = new AbortController();
    const get = async (extra = "") => {
      const res = await fetch(`/api/v1/${ADDRESS[catalog]}?q=${encodeURIComponent(q)}${club ? `&club=${club}` : ""}${extra}`, { signal: controller.signal });
      const body = (await res.json().catch(() => null)) as (Answers[K] & { error?: string }) | null;
      return { ok: res.ok && body !== null, body };
    };
    const timer = setTimeout(async () => {
      let answered = false;
      setSearch((s) => ({ ...s, status: "loading", settled: s.status === "error" ? "" : s.settled, error: null }));
      if (instant) {
        get("&suggest=1")
          .then(({ ok, body }) => {
            const some = ok && body && "results" in body && body.results.length > 0;
            if (some && !answered && !controller.signal.aborted) setSearch((s) => ({ ...s, found: body, settled: "" }));
          })
          .catch(() => {}); // The full answer is on its way.
      }
      const answer = await get().catch(() => ({ ok: false, body: null }));
      // Typing on stops the last search; that isn't a failure.
      if (controller.signal.aborted) return;
      answered = true;
      if (answer.ok) setSearch({ status: "done", found: answer.body, settled: q, error: null });
      else setSearch((s) => ({ ...s, status: "error", settled: q, error: answer.body?.error ?? null }));
    }, waitMs);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [catalog, q, asks, waitMs, instant, club]);

  return search;
}

/** The answer for exactly these words, or null while it's on its way (or didn't come). */
export function answeredFor<T>(search: Search<T>, text: string): T | null {
  return search.status === "done" && search.settled === text.trim() ? search.found : null;
}
