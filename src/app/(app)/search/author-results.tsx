"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { AuthorPhoto } from "@/components/author-photo";
import { SectionCard } from "@/components/ui/section-card";
import { authorHref, authorLine, mergeAuthors, type Author, type AuthorResult } from "@/domain/author-search";
import { useTally } from "./tally";

/**
 * Authors that fit what you typed: the authors of your own books at once (`mine`, matched on
 * the server), then the catalog's a moment later. A tap opens the author's page.
 * With `quiet` (the All view) the card isn't shown while it has nothing.
 */
export function AuthorResults({ q, mine, limit, more, quiet = false }: { q: string; mine: AuthorResult[]; limit: number; more?: string; quiet?: boolean }) {
  const [found, setFound] = useState<{ q: string; authors: Author[] }>({ q: "", authors: [] });
  const [status, setStatus] = useState<"loading" | "done">("loading");
  const asks = q.trim().length >= 3;

  useEffect(() => {
    if (!asks) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      setStatus("loading");
      try {
        const res = await fetch(`/api/v1/authors/search?q=${encodeURIComponent(q)}`, { signal: controller.signal });
        const body = res.ok ? ((await res.json()) as { results?: Author[] }) : {};
        setFound({ q, authors: Array.isArray(body.results) ? body.results : [] });
        setStatus("done");
      } catch (error) {
        if ((error as Error).name === "AbortError") return;
        setFound({ q, authors: [] });
        setStatus("done");
      }
    }, 300);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [q, asks]);

  const loading = asks && (status === "loading" || found.q !== q);
  const all = mergeAuthors(mine, found.q === q ? found.authors : [], 50);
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
