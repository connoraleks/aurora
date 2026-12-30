"use client";

import { CandidateList } from "@/components/candidate-list";
import { SearchSays, useBookSearch } from "@/components/find-book";
import { SectionCard } from "@/components/ui/section-card";
import { withoutShown } from "@/domain/search";
import { BelowBooks } from "./by-hand";

/**
 * The Books view: books from the catalogs (instant matches from our own index first, then Open
 * Library and Google). `shown` are the keys (`bookKey`) of your own books listed just above,
 * which aren't repeated.
 */
export function CatalogBooks({ q, limit, shown = [] }: { q: string; limit: number; shown?: string[] }) {
  const search = useBookSearch(q);
  const fresh = withoutShown(search.books, shown);
  const books = fresh.slice(0, limit);

  // Everything the catalogs found is already listed under "In your library".
  if (search.status === "done" && fresh.length === 0 && search.books.length > 0) return null;

  return (
    <SectionCard title="Books">
      <div className="flex flex-col gap-3">
        {books.length > 0 && <CandidateList books={books} />}
        <SearchSays search={search} found={books.length} />
        {(search.status === "done" || search.status === "error") && <BelowBooks q={q} books={books} />}
      </div>
    </SectionCard>
  );
}
