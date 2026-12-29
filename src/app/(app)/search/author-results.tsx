"use client";

import { AuthorPhoto } from "@/components/author-photo";
import { ResultLink, ResultList } from "@/components/result-row";
import { SectionCard } from "@/components/ui/section-card";
import { answeredFor, useCatalogSearch } from "@/components/use-catalog-search";
import { authorHref, authorLine, mergeAuthors, type AuthorResult } from "@/domain/author-search";

/**
 * The Authors view: the authors of your own books at once (`mine`, matched on the server), then
 * the catalog's a moment later. A tap opens the author's page.
 */
export function AuthorResults({ q, mine, limit }: { q: string; mine: AuthorResult[]; limit: number }) {
  const search = useCatalogSearch("authors", q, { waitMs: 300, minLetters: 3 });
  const asks = q.trim().length >= 3;
  const answer = answeredFor(search, q);
  const authors = mergeAuthors(mine, answer?.results ?? [], limit);

  if (authors.length === 0) {
    const loading = asks && search.settled !== q.trim();
    return <p className="text-sm text-ink-muted">{loading ? "Searching…" : asks ? "No authors match. Try their last name." : "Type one more letter to look for authors."}</p>;
  }

  return (
    <SectionCard title="Authors">
      <ResultList>
        {authors.map((a) => (
          <ResultLink key={a.openLibraryKey ?? a.name} href={authorHref(a.name, a.openLibraryKey)} lead={<AuthorPhoto name={a.name} src={a.photoUrl} />} title={a.name} line={authorLine(a)} />
        ))}
      </ResultList>
    </SectionCard>
  );
}
