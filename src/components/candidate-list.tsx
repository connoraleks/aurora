"use client";

import { useState } from "react";
import { addToWantToReadAction, openSuggestionAction, readingItNowAction } from "@/app/(app)/shelf/discover/actions";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { knownLabel, type BookCandidate } from "@/domain/book-search";

const keyOf = (b: BookCandidate) => `${b.openLibraryId ?? b.googleBooksId ?? ""}-${b.isbn13 ?? b.title}`;

/**
 * Books from a catalog as rows: a tap opens the book's page (so you can look before you add),
 * "Want to read" adds it in one tap, and "Reading it now?" then takes that button's place for a
 * book you've already started. Used by Search and the author page (which leaves the
 * author out of each row: they're the page's title).
 */
export function CandidateList({ books, showAuthors = true }: { books: BookCandidate[]; showAuthors?: boolean }) {
  /** Added from this list, with the id each got in the catalog. */
  const [added, setAdded] = useState<Map<string, string>>(new Map());
  const [reading, setReading] = useState<Set<string>>(new Set());
  const [busy, setBusy] = useState<string | null>(null);

  const want = async (book: BookCandidate) => {
    const key = keyOf(book);
    setBusy(key);
    const fd = new FormData();
    fd.set("candidate", JSON.stringify(book));
    try {
      const bookId = await addToWantToReadAction(fd);
      if (bookId) setAdded((m) => new Map(m).set(key, bookId));
    } finally {
      setBusy(null);
    }
  };

  const readNow = async (book: BookCandidate) => {
    const key = keyOf(book);
    const bookId = added.get(key);
    if (!bookId) return;
    setBusy(key);
    try {
      if (await readingItNowAction(bookId)) setReading((s) => new Set(s).add(key));
    } finally {
      setBusy(null);
    }
  };

  return (
    <ul className="-my-3 flex flex-col divide-y divide-line">
      {books.map((book) => {
        const key = keyOf(book);
        const label = reading.has(key) ? "Reading now" : added.has(key) ? "Added to Want to read" : knownLabel(book);
        return (
          <li key={key} className="flex items-center gap-3 py-3">
            <form action={openSuggestionAction} className="min-w-0 flex-1">
              <input type="hidden" name="candidate" value={JSON.stringify(book)} />
              <button type="submit" className="flex w-full items-center gap-3 text-left hover:text-accent">
                <BookCover title={book.title} authors={book.authors} src={book.coverUrl} className="w-10 shrink-0" />
                <span className="flex min-w-0 flex-col">
                  <span className="truncate font-medium">{book.title}</span>
                  <span className="truncate text-sm text-ink-muted">{[showAuthors && book.authors.join(", "), book.publishedYear].filter(Boolean).join(" · ")}</span>
                  {label && <span className="truncate text-xs font-medium text-ink">{label}</span>}
                </span>
              </button>
            </form>
            {!book.shelf && !added.has(key) && (
              <Button type="button" size="sm" variant="secondary" disabled={busy === key} onClick={() => want(book)} aria-label={`Want to read ${book.title}`}>
                Want to read
              </Button>
            )}
            {added.has(key) && !reading.has(key) && (
              <Button type="button" size="sm" variant="secondary" disabled={busy === key} onClick={() => readNow(book)} aria-label={`Reading it now? Move ${book.title} to Reading now`}>
                Reading it now?
              </Button>
            )}
          </li>
        );
      })}
    </ul>
  );
}
