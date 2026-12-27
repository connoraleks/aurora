"use client";

import Link from "next/link";
import { CandidateList } from "@/components/candidate-list";
import { SectionCard } from "@/components/ui/section-card";
import { useCatalogSearch } from "@/components/use-catalog-search";
import { byHandHref, withoutShown } from "@/domain/search";
import { useNoResultsSignal } from "@/lib/usage-client";
import { useTally } from "./tally";

/**
 * Books from the catalogs (instant matches from our own index first, then Open Library and
 * Google). A tap opens the book's page; "Want to read" adds it in one tap.
 * `shown` are the keys (`bookKey`) of your own books listed just above, which aren't repeated.
 * With `quiet` (the All view) the card leaves the page when it has nothing, so a search for a
 * friend's name isn't headed by "No books match". It stays when the search itself failed, so
 * the page never says "Nothing matches" about a book it couldn't look for.
 */
export function CatalogBooks({ q, limit, more, shown = [], quiet = false }: { q: string; limit: number; more?: string; shown?: string[]; quiet?: boolean }) {
  const search = useCatalogSearch("books", q, { waitMs: 150, instant: true });
  const found = search.found?.results ?? [];
  const status = search.status === "idle" ? "loading" : search.status;

  const fresh = withoutShown(found, shown);
  const books = fresh.slice(0, limit);
  useNoResultsSignal("book", status === "done" && found.length === 0);
  // Books already listed under "In your library" were counted there.
  useTally("books", books.length > 0 || status === "error" ? "some" : status === "loading" ? "loading" : "none");

  // Everything the catalogs found is already listed under "In your library".
  if (status === "done" && fresh.length === 0 && found.length > 0) return null;
  if (quiet && status === "done" && books.length === 0) return null;

  return (
    <SectionCard title="Books">
      <div aria-live="polite" className="flex flex-col gap-3">
        {status === "loading" && books.length === 0 && <p className="text-sm text-ink-muted">Searching…</p>}
        {status === "error" && books.length === 0 && <p className="text-sm text-ink-muted">Book search isn&apos;t responding. Try again in a moment.</p>}
        {status === "done" && books.length === 0 && <p className="text-sm text-ink-muted">No books match. Try fewer words.</p>}
        {books.length > 0 && <CandidateList books={books} />}
        {more && fresh.length > limit && (
          <Link href={more} replace className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
            More books
          </Link>
        )}
        {status !== "loading" && (
          <Link href={byHandHref(q)} className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
            Can&apos;t find it? Add it by hand
          </Link>
        )}
        {books.some((b) => b.googleBooksId) && (
          <p className="text-xs text-ink-faint">
            Some results powered by{" "}
            <a href="https://books.google.com" target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink-muted">
              Google
            </a>
            .
          </p>
        )}
      </div>
    </SectionCard>
  );
}
