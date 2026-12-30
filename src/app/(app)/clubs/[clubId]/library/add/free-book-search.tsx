"use client";

import { useState, useTransition } from "react";
import { BookBox, PickList, PickRow } from "@/components/find-book";
import { Alert } from "@/components/ui/alert";
import { Card, CardBody } from "@/components/ui/card";
import { Field } from "@/components/ui/field";
import { useCatalogSearch } from "@/components/use-catalog-search";
import { editionsText, LIBRARY_ADD_ERRORS, type FreeBook } from "@/domain/club-library";
import { useNoResultsSignal } from "@/lib/usage-client";
import { addFreeBookAction } from "../actions";

/** Search the free libraries, with a few classics to start from, and put a book in the library. */
export function FreeBookSearch({ clubId, suggestions }: { clubId: string; suggestions: FreeBook[] }) {
  // The ones the page opened with: adding one marks it here rather than swapping the list.
  const [classics] = useState(suggestions);
  const [query, setQuery] = useState("");
  const [added, setAdded] = useState<ReadonlySet<string>>(new Set());

  const { status, found } = useCatalogSearch("free", query, { waitMs: 350, club: clubId });
  const searching = query.trim().length >= 2;
  const books = searching ? (status === "error" ? [] : (found?.results ?? [])) : classics;
  const nothing = searching && status === "done" && found?.results.length === 0;
  useNoResultsSignal("book", nothing);

  return (
    <div className="flex flex-col gap-6">
      <Field label="Title or author">
        {(props) => <BookBox {...props} value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Sherlock Holmes, Jane Austen…" />}
      </Field>
      <div aria-live="polite" className="flex flex-col gap-3">
        {searching && status === "loading" && <p className="text-sm text-ink-muted">Searching…</p>}
        {searching && status === "error" && <Alert tone="danger">{LIBRARY_ADD_ERRORS.unreachable}</Alert>}
        {nothing && <p className="text-sm text-ink-muted">No free edition found. Try fewer words, or the original title.</p>}
        {books.length > 0 && (
          <Card>
            <CardBody className="flex flex-col gap-1">
              {!searching && <h2 className="font-display text-lg font-semibold">Try one of these</h2>}
              <PickList>
                {books.map((book) => (
                  <FreeBookRow
                    key={keyOf(book)}
                    clubId={clubId}
                    book={book}
                    inLibrary={book.inLibrary || added.has(keyOf(book))}
                    onAdded={() => setAdded((before) => new Set(before).add(keyOf(book)))}
                  />
                ))}
              </PickList>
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
    <PickRow
      book={{ title: book.title, authors: book.authors, cover: book.coverUrl }}
      line={[book.authors.join(", "), editionsText(book)].filter(Boolean).join(" · ")}
      action={inLibrary ? "In the library" : "Add"}
      busy={pending}
      problem={problem}
      onPick={inLibrary ? undefined : add}
    />
  );
}
