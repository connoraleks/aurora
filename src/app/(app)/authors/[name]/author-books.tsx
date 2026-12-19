"use client";

import { useEffect, useState } from "react";
import { CandidateList } from "@/components/candidate-list";
import { SectionCard } from "@/components/ui/section-card";
import type { BookCandidate } from "@/domain/book-search";
import { withoutShown } from "@/domain/search";

/**
 * "Books by <name>": the author's books from the catalog, asked for once the page is up (the
 * catalog can take a moment). `shown` are your own books listed above, which aren't repeated.
 */
export function AuthorBooks({ name, openLibraryKey, shown }: { name: string; openLibraryKey: string | null; shown: string[] }) {
  const [books, setBooks] = useState<BookCandidate[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "done">("loading");

  useEffect(() => {
    const controller = new AbortController();
    const params = new URLSearchParams({ name });
    if (openLibraryKey) params.set("key", openLibraryKey);
    fetch(`/api/v1/authors/books?${params}`, { signal: controller.signal })
      .then(async (res) => {
        if (!res.ok) throw new Error(String(res.status));
        const body = (await res.json()) as { books?: BookCandidate[] };
        setBooks(Array.isArray(body.books) ? body.books : []);
        setStatus("done");
      })
      .catch((error) => {
        if ((error as Error).name !== "AbortError") setStatus("error");
      });
    return () => controller.abort();
  }, [name, openLibraryKey]);

  const fresh = withoutShown(books, shown);

  return (
    <SectionCard title={`Books by ${name}`}>
      <div aria-live="polite" className="flex flex-col gap-3">
        {status === "loading" && <p className="text-sm text-ink-muted">Loading books…</p>}
        {status === "error" && <p className="text-sm text-ink-muted">Couldn&apos;t load books by {name}. Try again in a moment.</p>}
        {status === "done" && fresh.length === 0 && <p className="text-sm text-ink-muted">{shown.length > 0 ? "No other books found." : "No books found."}</p>}
        {fresh.length > 0 && <CandidateList books={fresh} showAuthors={false} />}
      </div>
    </SectionCard>
  );
}
