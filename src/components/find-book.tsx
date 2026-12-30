"use client";

import type { ComponentProps, ReactNode } from "react";
import { ResultText } from "@/components/result-row";
import { BookCover } from "@/components/ui/book-cover";
import { buttonClasses } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Input } from "@/components/ui/field";
import { useCatalogSearch } from "@/components/use-catalog-search";
import { knownLabel, type BookCandidate } from "@/domain/book-search";
import { MIN_QUERY, searchSays, type SearchWords } from "@/domain/search";
import { useNoResultsSignal } from "@/lib/usage-client";

/**
 * Finding a book to pick, for every screen that asks for one: a box, the books under it as you
 * type, and what it says while it looks. A screen brings what happens when a book is tapped.
 * The iPhone app's is Search/FindBook.swift.
 */

/** The box a book's name is typed in. */
export function BookBox({ className, ...props }: Omit<ComponentProps<typeof Input>, "type">) {
  return <Input type="search" autoComplete="off" enterKeyHint="search" placeholder="Title, author or ISBN" className={className} {...props} />;
}

/**
 * The books that fit what's typed: from our own list at once, then from the full catalog.
 * `typed` is false until there are enough letters to look for.
 */
export function useBookSearch(text: string) {
  const search = useCatalogSearch("books", text, { waitMs: 150, instant: true });
  const typed = text.trim().length >= MIN_QUERY;
  const books = typed ? (search.found?.results ?? []) : [];
  useNoResultsSignal("book", typed && search.status === "done" && books.length === 0);
  return { typed, status: search.status, books };
}

/**
 * A book in the list, picked with a tap anywhere on it. `action` is the word on its button, and
 * `on` fills it in (it's on the shelf already). Without `onPick` the row only says `action`.
 */
export function PickRow({
  book,
  line = book.authors.join(", "),
  note,
  action = "Add",
  label = [`${action} ${book.title}`, ...(book.authors.length > 0 ? [`by ${book.authors.join(", ")}`] : [])].join(" "),
  on = false,
  busy = false,
  problem,
  onPick,
}: {
  book: { title: string; authors: string[]; cover: string | null };
  /** Under the title: who wrote it, unless there's more to say. */
  line?: string;
  note?: string | null;
  action?: string;
  /** What the row does, for someone who can't see it. */
  label?: string;
  on?: boolean;
  busy?: boolean;
  problem?: string | null;
  onPick?: () => void;
}) {
  const text = <ResultText small lead={<BookCover title={book.title} authors={book.authors} src={book.cover} className="w-10" />} title={book.title} line={line} note={note} />;
  const row = "flex min-h-11 w-full items-center gap-3 py-2.5 text-left";
  return (
    <li>
      {onPick ? (
        <button type="button" onClick={onPick} disabled={busy} aria-label={label} className={`${row} group`}>
          {text}
          <span aria-hidden className={buttonClasses({ size: "sm", variant: on ? "primary" : "secondary", className: `ml-auto shrink-0 ${on ? "group-hover:bg-primary-hover" : "group-hover:border-line-strong group-hover:bg-surface-sunken"}` })}>
            {busy ? "Adding…" : action}
          </span>
        </button>
      ) : (
        <div className={row}>
          {text}
          <span className="ml-auto shrink-0 text-sm text-ink-muted">{action}</span>
        </div>
      )}
      {problem && <ErrorText className="pb-2.5">{problem}</ErrorText>}
    </li>
  );
}

/** The list the rows stand in, under its name when there are two. */
export function PickList({ title, children }: { title?: string; children: ReactNode }) {
  const list = <ul className="flex flex-col divide-y divide-line">{children}</ul>;
  if (!title) return list;
  return (
    <section>
      <h3 className="text-sm font-semibold text-ink-muted">{title}</h3>
      {list}
    </section>
  );
}

/** A book from the catalog as PickRow takes it: who wrote it and when, and whether you or someone you know has it. */
export const catalogPick = (book: BookCandidate) => ({
  book: { title: book.title, authors: book.authors, cover: book.coverUrl },
  line: [book.authors.join(", "), book.publishedYear].filter(Boolean).join(" · "),
  note: knownLabel(book),
});

/** Under the books: that it's looking, that it couldn't, or that nothing fits. `idle` is for before you type. */
export function SearchSays({ search, idle = "", ...words }: { search: { typed: boolean; status: ReturnType<typeof useBookSearch>["status"] }; idle?: ReactNode } & SearchWords) {
  return (
    <p role="status" className="text-sm text-ink-muted empty:hidden">
      {search.typed ? searchSays(search.status, words) : idle}
    </p>
  );
}

/** Google's credit, owed wherever one of its books shows. */
export function GoogleBooksCredit({ books }: { books: readonly Pick<BookCandidate, "googleBooksId">[] }) {
  if (!books.some((b) => b.googleBooksId)) return null;
  return (
    <p className="text-xs text-ink-faint">
      Some results powered by{" "}
      <a href="https://books.google.com" target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink-muted">
        Google
      </a>
      .
    </p>
  );
}
