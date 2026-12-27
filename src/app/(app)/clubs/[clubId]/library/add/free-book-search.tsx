"use client";

import { useEffect, useState, useTransition } from "react";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { Field, Input } from "@/components/ui/field";
import { editionsText, LIBRARY_ADD_ERRORS, type FreeBook } from "@/domain/club-library";
import { useNoResultsSignal } from "@/lib/usage-client";
import { addFreeBookAction } from "../actions";

/** Search the free libraries, with a few classics to start from, and put a book in the library. */
export function FreeBookSearch({ clubId, suggestions }: { clubId: string; suggestions: FreeBook[] }) {
  // The ones the page opened with: adding one marks it here rather than swapping the list.
  const [classics] = useState(suggestions);
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<FreeBook[]>([]);
  const [searchStatus, setStatus] = useState<"loading" | "error" | "done">("loading");
  const [added, setAdded] = useState<ReadonlySet<string>>(new Set());

  useEffect(() => {
    const q = query.trim();
    if (q.length < 2) return;
    const controller = new AbortController();
    const timer = setTimeout(async () => {
      setStatus("loading");
      try {
        const res = await fetch(`/api/v1/books/free?club=${clubId}&q=${encodeURIComponent(q)}`, { signal: controller.signal });
        if (!res.ok) throw new Error(String(res.status));
        setFound(((await res.json()) as { results: FreeBook[] }).results);
        setStatus("done");
      } catch (error) {
        if ((error as Error).name !== "AbortError") setStatus("error");
      }
    }, 350);
    return () => {
      clearTimeout(timer);
      controller.abort();
    };
  }, [query, clubId]);

  const searching = query.trim().length >= 2;
  const books = searching ? (searchStatus === "error" ? [] : found) : classics;
  const nothing = searching && searchStatus === "done" && found.length === 0;
  useNoResultsSignal("book", nothing);

  return (
    <div className="flex flex-col gap-6">
      <Field label="Title or author">
        {(props) => <Input {...props} type="search" value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Sherlock Holmes, Jane Austen…" />}
      </Field>
      <div aria-live="polite" className="flex flex-col gap-3">
        {searching && searchStatus === "loading" && <p className="text-sm text-ink-muted">Searching…</p>}
        {searching && searchStatus === "error" && <Alert tone="danger">{LIBRARY_ADD_ERRORS.unreachable}</Alert>}
        {nothing && <p className="text-sm text-ink-muted">No free edition found. Try fewer words, or the original title.</p>}
        {books.length > 0 && (
          <Card>
            <CardBody className="flex flex-col gap-1">
              {!searching && <h2 className="font-display text-lg font-semibold">Try one of these</h2>}
              <ul className="flex flex-col divide-y divide-line">
                {books.map((book) => (
                  <FreeBookRow
                    key={keyOf(book)}
                    clubId={clubId}
                    book={book}
                    inLibrary={book.inLibrary || added.has(keyOf(book))}
                    onAdded={() => setAdded((before) => new Set(before).add(keyOf(book)))}
                  />
                ))}
              </ul>
            </CardBody>
          </Card>
        )}
      </div>
    </div>
  );
}

const keyOf = (book: FreeBook) => book.bookId ?? `${book.title}|${book.authors[0] ?? ""}|${book.publishedYear ?? ""}`;

function FreeBookRow({ clubId, book, inLibrary, onAdded }: { clubId: string; book: FreeBook; inLibrary: boolean; onAdded: () => void }) {
  const [pending, start] = useTransition();
  const [problem, setProblem] = useState<string | null>(null);
  const add = () =>
    start(async () => {
      setProblem(null);
      const result = await addFreeBookAction(clubId, book.bookId ? { bookId: book.bookId } : { candidate: book.candidate });
      if (result.error) setProblem(result.error);
      else onAdded();
    });
  return (
    <li className="flex flex-col gap-2 py-3">
      <div className="flex items-center gap-4">
        <BookCover title={book.title} authors={book.authors} src={book.coverUrl} className="w-11 shrink-0" />
        <div className="flex min-w-0 flex-1 flex-col">
          <span className="font-semibold text-ink">{book.title}</span>
          <span className="text-sm text-ink-muted">{book.authors.join(", ")}</span>
          <span className="text-xs text-ink-faint">{editionsText(book)}</span>
        </div>
        {inLibrary ? (
          <span className="shrink-0 text-sm text-ink-muted">In the library</span>
        ) : (
          <Button size="sm" variant="secondary" onClick={add} disabled={pending} aria-label={`Add ${book.title}`}>
            {pending ? "Adding…" : "Add"}
          </Button>
        )}
      </div>
      {problem && (
        <p role="alert" className="text-sm text-danger">
          {problem}
        </p>
      )}
    </li>
  );
}
