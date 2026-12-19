"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { SectionCard } from "@/components/ui/section-card";
import { knownLabel, type BookCandidate } from "@/domain/book-search";
import { withoutShown } from "@/domain/search";
import { useNoResultsSignal } from "@/lib/usage-client";
import { openSuggestionAction, wantToReadAction } from "../shelf/discover/actions";

const keyOf = (b: BookCandidate) => `${b.openLibraryId ?? b.googleBooksId ?? ""}-${b.isbn13 ?? b.title}`;

/**
 * Books from the catalogs (the same search as Add a book: instant matches first, then Open
 * Library and Google). A tap opens the book's page; "Want to read" adds it in one tap.
 * `shown` are the keys (`bookKey`) of your own books listed just above, which aren't repeated.
 */
export function CatalogBooks({ q, limit, more, shown = [] }: { q: string; limit: number; more?: string; shown?: string[] }) {
  const [found, setFound] = useState<{ q: string; books: BookCandidate[] }>({ q: "", books: [] });
  const [status, setStatus] = useState<"loading" | "error" | "done">("loading");
  const [added, setAdded] = useState<Set<string>>(new Set());
  const [busy, setBusy] = useState<string | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    const get = async (suggest: boolean) => {
      const res = await fetch(`/api/v1/books/search?q=${encodeURIComponent(q)}${suggest ? "&suggest=1" : ""}`, { signal: controller.signal });
      if (!res.ok) throw new Error(String(res.status));
      return (await res.json()) as { results: BookCandidate[] };
    };
    let answered = false;
    // Deferred a tick so typing quickly doesn't start a search per letter.
    const timer = setTimeout(() => {
      setStatus("loading");
      get(true)
        .then((body) => {
          if (!answered && !controller.signal.aborted && body.results.length) setFound({ q, books: body.results });
        })
        .catch(() => {});
      get(false)
        .then((body) => {
          answered = true;
          setFound({ q, books: body.results });
          setStatus("done");
        })
        .catch((error) => {
          if ((error as Error).name !== "AbortError") setStatus("error");
        });
    }, 150);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [q]);

  const fresh = withoutShown(found.books, shown);
  const books = fresh.slice(0, limit);
  useNoResultsSignal("book", status === "done" && found.books.length === 0);

  const want = async (book: BookCandidate) => {
    const key = keyOf(book);
    setBusy(key);
    const fd = new FormData();
    fd.set("candidate", JSON.stringify(book));
    try {
      await wantToReadAction(fd);
      setAdded((s) => new Set(s).add(key));
    } finally {
      setBusy(null);
    }
  };

  // Everything the catalogs found is already listed under "In your library".
  if (status === "done" && fresh.length === 0 && found.books.length > 0) return null;

  return (
    <SectionCard title="Books">
      <div aria-live="polite" className="flex flex-col gap-3">
        {status === "loading" && books.length === 0 && <p className="text-sm text-ink-muted">Searching…</p>}
        {status === "error" && books.length === 0 && <p className="text-sm text-ink-muted">Book search isn&apos;t responding. Try again in a moment.</p>}
        {status === "done" && books.length === 0 && (
          <p className="text-sm text-ink-muted">
            No books match. Try fewer words, or{" "}
            <Link href="/books/add" className="underline underline-offset-2 hover:text-ink">
              add it by hand
            </Link>
            .
          </p>
        )}
        {books.length > 0 && (
          <ul className="-my-3 flex flex-col divide-y divide-line">
            {books.map((book) => {
              const key = keyOf(book);
              const label = added.has(key) ? "Added to Want to read" : knownLabel(book);
              return (
                <li key={key} className="flex items-center gap-3 py-3">
                  <form action={openSuggestionAction} className="min-w-0 flex-1">
                    <input type="hidden" name="candidate" value={JSON.stringify(book)} />
                    <button type="submit" className="flex w-full items-center gap-3 text-left hover:text-accent">
                      <BookCover title={book.title} authors={book.authors} src={book.coverUrl} className="w-10 shrink-0" />
                      <span className="flex min-w-0 flex-col">
                        <span className="truncate font-medium">{book.title}</span>
                        <span className="truncate text-sm text-ink-muted">
                          {[book.authors.join(", "), book.publishedYear].filter(Boolean).join(" · ")}
                        </span>
                        {label && <span className="truncate text-xs font-medium text-ink">{label}</span>}
                      </span>
                    </button>
                  </form>
                  {!book.shelf && !added.has(key) && (
                    <Button
                      type="button"
                      size="sm"
                      variant="secondary"
                      disabled={busy === key}
                      onClick={() => want(book)}
                      aria-label={`Want to read ${book.title}`}
                    >
                      Want to read
                    </Button>
                  )}
                </li>
              );
            })}
          </ul>
        )}
        {more && fresh.length > limit && (
          <Link href={more} replace className="tap-target self-start text-sm font-medium text-ink-muted hover:text-ink">
            More books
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
