"use client";

import { useEffect, useState, useTransition } from "react";
import { Button } from "@/components/ui/button";
import type { AudibleCandidate } from "@/domain/audible";
import { formatDuration } from "@/domain/progress";
import { fetchAudibleChaptersAction, searchAudibleAction } from "../chapter-actions";

/**
 * Shown in Log progress's Chapter tab when the book has no chapter list yet: looks the book
 * up on Audible straight away, so one click on the right edition fills the chapters in for
 * everyone reading it. Audible chapters work for paper and ebook logs too (they map to percents).
 * Matches the iPhone's ChapterFinderSection.
 */
export function ChapterFinder({ bookId, searchHint }: { bookId: string; searchHint: string }) {
  const [results, setResults] = useState<AudibleCandidate[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, startTransition] = useTransition();

  useEffect(() => {
    let live = true;
    searchAudibleAction(searchHint)
      .then((found) => {
        if (!live) return;
        if ("error" in found) setError(found.error);
        else {
          setResults(found.slice(0, 4));
          if (found.length === 0)
            setError(
              "Audible has no match by that title. Find it under Chapters on this page, or type the chapters in there.",
            );
        }
      })
      .catch(() => live && setError("Audible search isn't responding. Try again in a moment."));
    return () => {
      live = false;
    };
  }, [searchHint]);

  function pick(asin: string) {
    setError(null);
    startTransition(async () => {
      // Saving revalidates the book page, so the chapter picker replaces this list.
      const result = await fetchAudibleChaptersAction(bookId, asin);
      if (result.error) setError(result.error);
    });
  }

  return (
    <div className="flex flex-col gap-2 text-sm text-ink-muted">
      <p className="font-medium text-ink">No chapter list yet</p>
      {results == null && error == null && <p>Looking for this book on Audible…</p>}
      {results && results.length > 0 && (
        <ul className="flex flex-col divide-y divide-line rounded-xl border border-line">
          {results.map((r) => (
            <li key={r.asin} className="flex items-center justify-between gap-3 px-3 py-2">
              <div className="min-w-0">
                <p className="truncate font-medium text-ink">{r.title}</p>
                <p className="truncate text-xs text-ink-faint">
                  {[
                    r.authors.join(", "),
                    r.narrators.length ? `read by ${r.narrators.join(", ")}` : null,
                    r.runtimeSeconds ? formatDuration(r.runtimeSeconds) : null,
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                </p>
              </div>
              <Button type="button" size="sm" onClick={() => pick(r.asin)} disabled={busy}>
                {busy ? "Adding…" : "Use this"}
              </Button>
            </li>
          ))}
        </ul>
      )}
      {error && <p className="text-warning">{error}</p>}
      <p className="text-xs text-ink-faint">
        Pick your audiobook&apos;s edition to add its chapters for everyone reading this book. Only chapter names and
        times are saved. To search differently or type them in, use Chapters on this page.
      </p>
    </div>
  );
}
