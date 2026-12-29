"use client";

import Link from "next/link";
import { useState } from "react";
import { addToWantToReadAction, openSuggestionAction, readingItNowAction } from "@/app/(app)/shelf/discover/actions";
import { BookMenu } from "@/components/book-menu";
import { MorphCover } from "@/components/cover-morph";
import { AddDot, ResultList, ResultText, resultOpens } from "@/components/result-row";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { showNote } from "@/components/ui/note";
import type { QuickList } from "@/components/use-quick-shelve";
import { knownLabel, type BookCandidate } from "@/domain/book-search";
import { cn } from "@/lib/cn";

/** One catalog result, told apart from the others in a list. */
export const candidateKey = (b: BookCandidate) => `${b.openLibraryId ?? b.googleBooksId ?? ""}-${b.isbn13 ?? b.title}`;

const LISTED: Record<QuickList, string> = { want_to_read: "Added to Want to read", reading: "Reading now", finished: "Added to Read" };

export interface AddedBook {
  bookId: string;
  list: QuickList;
}

/** The books added from a list of catalog results, and the ways to add one: the list's rows share it. */
export function useCandidates() {
  /** By candidateKey, with the id each got in the catalog. */
  const [added, setAdded] = useState<ReadonlyMap<string, AddedBook>>(new Map());
  const [busy, setBusy] = useState<string | null>(null);
  const mark = (key: string, book: AddedBook) => setAdded((m) => new Map(m).set(key, book));

  async function doing(key: string, work: () => Promise<AddedBook | null>) {
    setBusy(key);
    try {
      const book = await work().catch(() => null);
      if (book) mark(key, book);
      else showNote({ text: "Couldn't add it. Try again." });
    } finally {
      setBusy(null);
    }
  }

  return {
    added,
    busy,
    mark,
    want: (book: BookCandidate, key = candidateKey(book)) =>
      doing(key, async () => {
        const fd = new FormData();
        fd.set("candidate", JSON.stringify(book));
        const bookId = await addToWantToReadAction(fd);
        return bookId ? { bookId, list: "want_to_read" } : null;
      }),
    readNow: (key: string) =>
      doing(key, async () => {
        const bookId = added.get(key)?.bookId;
        return bookId && (await readingItNowAction(bookId)) ? { bookId, list: "reading" } : null;
      }),
  };
}

export type Candidates = ReturnType<typeof useCandidates>;

/**
 * A book from a catalog as a row: a tap opens its page (so you can look before you add), +
 * puts it on Want to read, and "Reading it now?" then takes the button's place for one you've
 * already started. Holding the row, or a right-click, has the rest.
 */
export function CandidateRow({ book, line, title = book.title, candidates, rowKey = candidateKey(book) }: { book: BookCandidate; line: string; title?: string; candidates: Candidates; rowKey?: string }) {
  const mine = candidates.added.get(rowKey);
  const busy = candidates.busy === rowKey;
  const text = { title, line, note: mine ? LISTED[mine.list] : knownLabel(book) };
  const has = !!book.shelf && !mine;
  return (
    <li>
      <BookMenu
        bookId={mine?.bookId ?? null}
        candidate={book}
        title={book.title}
        onAdded={(bookId, list) => candidates.mark(rowKey, { bookId, list })}
        compact={!has}
        row={has ? "middle" : false}
      >
        <div className={cn("flex items-center gap-3 py-3", has && "pr-10")}>
          {mine ? (
            <Link href={`/books/${mine.bookId}`} className={resultOpens}>
              <ResultText {...text} lead={<MorphCover bookId={mine.bookId} title={book.title} authors={book.authors} src={book.coverUrl} className="w-12" />} />
            </Link>
          ) : (
            <form action={openSuggestionAction} className="flex min-w-0 flex-1">
              <input type="hidden" name="candidate" value={JSON.stringify(book)} />
              <button type="submit" className={resultOpens}>
                <ResultText {...text} lead={<BookCover title={book.title} authors={book.authors} src={book.coverUrl} className="w-12" />} />
              </button>
            </form>
          )}
          {!book.shelf && !mine && <AddDot title={book.title} disabled={busy} onClick={() => candidates.want(book, rowKey)} />}
          {mine?.list === "want_to_read" && (
            <Button type="button" size="sm" variant="secondary" className="shrink-0" disabled={busy} onClick={() => candidates.readNow(rowKey)} aria-label={`Reading it now? Move ${book.title} to Reading now`}>
              Reading it now?
            </Button>
          )}
        </div>
      </BookMenu>
    </li>
  );
}

/** A book in your library as a row of the same list, with its ⋯ menu. */
export function LibraryRow({ bookId, title, shownTitle = title, authors, coverUrl, line }: { bookId: string; title: string; shownTitle?: string; authors: string[]; coverUrl: string | null; line: string }) {
  return (
    <li>
      <BookMenu bookId={bookId} title={title} row="middle">
        <Link href={`/books/${bookId}`} className={cn(resultOpens, "py-3 pr-10")}>
          <ResultText title={shownTitle} line={line} lead={<MorphCover bookId={bookId} title={title} authors={authors} src={coverUrl} className="w-12" />} />
        </Link>
      </BookMenu>
    </li>
  );
}

/** "Frank Herbert · 1969" */
export const candidateLine = (b: Pick<BookCandidate, "authors" | "publishedYear">, kind?: string) => [kind, b.authors.join(", "), b.publishedYear].filter(Boolean).join(" · ");

/** Books from a catalog, one under the other. */
export function CandidateList({ books }: { books: BookCandidate[] }) {
  const candidates = useCandidates();
  return (
    <ResultList>
      {books.map((book) => (
        <CandidateRow key={candidateKey(book)} book={book} line={candidateLine(book)} candidates={candidates} />
      ))}
    </ResultList>
  );
}
