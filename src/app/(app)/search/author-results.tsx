"use client";

import Link from "next/link";
import { AuthorPhoto } from "@/components/author-photo";
import { SectionCard } from "@/components/ui/section-card";
import { useCatalogSearch } from "@/components/use-catalog-search";
import { authorHref, authorLine, mergeAuthors, type AuthorResult } from "@/domain/author-search";
import { useTally } from "./tally";

/**
 * Authors that fit what you typed: the authors of your own books at once (`mine`, matched on
 * the server), then the catalog's a moment later. A tap opens the author's page.
 * With `quiet` (the All view) the card isn't shown while it has nothing.
 */
export function AuthorResults({ q, mine, limit, more, quiet = false }: { q: string; mine: AuthorResult[]; limit: number; more?: string; quiet?: boolean }) {
  const search = useCatalogSearch("authors", q, { waitMs: 300, minLetters: 3 });
  const asks = q.trim().length >= 3;
  const settled = search.settled === q.trim();
  const loading = asks && (search.status === "loading" || !settled);
  const all = mergeAuthors(mine, settled && search.status !== "error" ? (search.found?.results ?? []) : [], 50);
  const authors = all.slice(0, limit);
  useTally("authors", authors.length > 0 ? "some" : loading ? "loading" : "none");

  if (authors.length === 0 && (quiet || loading)) return quiet ? null : <p className="text-sm text-ink-muted">Searching…</p>;
  if (authors.length === 0 && !asks) return <p className="text-sm text-ink-muted">Type one more letter to look for authors.</p>;
  if (authors.length === 0) return <p className="text-sm text-ink-muted">No authors match. Try their last name.</p>;

  return (
    <SectionCard title="Authors">
      <ul className="-my-3 flex flex-col divide-y divide-line">
        {authors.map((a) => {
          const line = authorLine(a);
          return (
            <li key={a.openLibraryKey ?? a.name}>
              <Link href={authorHref(a.name, a.openLibraryKey)} className="flex items-center gap-3 py-3 hover:text-accent">
                <AuthorPhoto name={a.name} src={a.photoUrl} />
                <span className="flex min-w-0 flex-col">
                  <span className="truncate font-medium">{a.name}</span>
                  {line && <span className="truncate text-sm text-ink-muted">{line}</span>}
                </span>
              </Link>
            </li>
          );
        })}
      </ul>
      {more && all.length > limit && (
        <Link href={more} replace className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
          More authors
        </Link>
      )}
    </SectionCard>
  );
}
