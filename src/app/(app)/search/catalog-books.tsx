"use client";

import { CandidateList } from "@/components/candidate-list";
import { SectionCard } from "@/components/ui/section-card";
import { useCatalogSearch } from "@/components/use-catalog-search";
import { withoutShown } from "@/domain/search";
import { useNoResultsSignal } from "@/lib/usage-client";
import { BelowBooks } from "./by-hand";

/**
 * The Books view: books from the catalogs (instant matches from our own index first, then Open
 * Library and Google). `shown` are the keys (`bookKey`) of your own books listed just above,
 * which aren't repeated.
 */
export function CatalogBooks({ q, limit, shown = [] }: { q: string; limit: number; shown?: string[] }) {
  const search = useCatalogSearch("books", q, { waitMs: 150, instant: true });
  const found = search.found?.results ?? [];
  const status = search.status === "idle" ? "loading" : search.status;

  const fresh = withoutShown(found, shown);
  const books = fresh.slice(0, limit);
  useNoResultsSignal("book", status === "done" && found.length === 0);

  // Everything the catalogs found is already listed under "In your library".
  if (status === "done" && fresh.length === 0 && found.length > 0) return null;

  return (
    <SectionCard title="Books">
      <div aria-live="polite" className="flex flex-col gap-3">
        {status === "loading" && books.length === 0 && <p className="text-sm text-ink-muted">Searching…</p>}
        {status === "error" && books.length === 0 && <p className="text-sm text-ink-muted">Book search isn&apos;t responding. Try again in a moment.</p>}
        {status === "done" && books.length === 0 && <p className="text-sm text-ink-muted">No books match. Try fewer words.</p>}
        {books.length > 0 && <CandidateList books={books} />}
        {status !== "loading" && <BelowBooks q={q} google={books.some((b) => b.googleBooksId)} />}
      </div>
    </SectionCard>
  );
}
