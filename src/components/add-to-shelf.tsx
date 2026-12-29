"use client";

import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { addBooksToShelfAction, addCandidateToShelfAction, shelfPicksAction, takeOffShelfAction } from "@/app/(app)/shelf/actions";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Dialog, DialogClose } from "@/components/ui/dialog";
import { ErrorText } from "@/components/ui/error-text";
import { Input } from "@/components/ui/field";
import { themeRoot } from "@/components/ui/theme-root";
import { useCatalogSearch } from "@/components/use-catalog-search";
import { libraryPicks, type ShelfPick } from "@/domain/add-to-shelf";
import { knownLabel, type BookCandidate } from "@/domain/book-search";
import { bookKey, LIBRARY_STATUS_LABELS, MIN_QUERY, withoutShown } from "@/domain/search";
import { DIDNT_SAVE } from "@/domain/shelve";
import { useNoResultsSignal } from "@/lib/usage-client";

interface OpenShelf {
  id: string;
  name: string;
  entryIds: string[];
}

const CATALOG_SHOWN = 12;

/**
 * "Add books" on one of your shelves: finds books in your library and new ones, puts them on the
 * shelf with one tap, and closes back to it. The iPhone's is AddToShelfSheet.
 */
export function AddToShelfButton({ shelf }: { shelf: OpenShelf }) {
  const [open, setOpen] = useState(false);
  return (
    <>
      <Button size="sm" className="lg:h-9" aria-haspopup="dialog" onClick={() => setOpen(true)}>
        Add books
      </Button>
      {open && createPortal(<AddToShelfDialog shelf={shelf} onClose={() => setOpen(false)} />, themeRoot())}
    </>
  );
}

const keyOf = (b: BookCandidate) => `${b.openLibraryId ?? b.googleBooksId ?? ""}-${b.isbn13 ?? b.title}`;

/** Your library, loaded once this opens. `null` until it's here. */
function useLibrary() {
  const [library, setLibrary] = useState<ShelfPick[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [turn, setTurn] = useState(0);
  useEffect(() => {
    let gone = false;
    shelfPicksAction().then(
      (books) => !gone && setLibrary(books),
      () => !gone && setFailed(true),
    );
    return () => {
      gone = true;
    };
  }, [turn]);
  const retry = () => {
    setFailed(false);
    setTurn((n) => n + 1);
  };
  return { library, failed, retry };
}

function AddToShelfDialog({ shelf, onClose }: { shelf: OpenShelf; onClose: () => void }) {
  const { library, failed, retry } = useLibrary();
  const [query, setQuery] = useState("");
  const [opened] = useState(() => new Set(shelf.entryIds));
  /** Taps here, by copy: on the shelf or off it. They show before the page has caught up. */
  const [taps, setTaps] = useState<ReadonlyMap<string, boolean>>(new Map());
  /** Books added from the catalog, with the copy each became. */
  const [made, setMade] = useState<ReadonlyMap<string, string>>(new Map());
  const [adding, setAdding] = useState<ReadonlySet<string>>(new Set());
  const [error, setError] = useState<string | null>(null);

  const q = query.trim();
  const typed = q.length >= MIN_QUERY;
  const search = useCatalogSearch("books", q, { waitMs: 150, instant: true });
  const mine = libraryPicks(query, library ?? [], { opened, fromCatalog: new Set(made.values()) });
  const found = search.found?.results ?? [];
  const others = typed ? withoutShown(found, mine.map((e) => bookKey(e.book.title, e.book.authors[0]))).slice(0, CATALOG_SHOWN) : [];
  const nothing = typed && library !== null && search.status === "done" && mine.length + others.length === 0;
  useNoResultsSignal("book", typed && search.status === "done" && found.length === 0);

  const isOn = (entryId: string) => taps.get(entryId) ?? shelf.entryIds.includes(entryId);

  const tap = async (entryId: string) => {
    const on = !isOn(entryId);
    setError(null);
    setTaps((t) => new Map(t).set(entryId, on));
    const fd = new FormData();
    fd.set("shelfId", shelf.id);
    fd.set("entryIds", JSON.stringify([entryId]));
    const { ok } = await (on ? addBooksToShelfAction(fd) : takeOffShelfAction(fd)).catch(() => ({ ok: false }));
    if (ok) return;
    setTaps((t) => new Map(t).set(entryId, !on));
    setError(DIDNT_SAVE);
  };

  const addNew = async (book: BookCandidate) => {
    const key = keyOf(book);
    setError(null);
    setAdding((s) => new Set(s).add(key));
    const fd = new FormData();
    fd.set("shelfId", shelf.id);
    fd.set("candidate", JSON.stringify(book));
    const { entryId } = await addCandidateToShelfAction(fd).catch(() => ({ entryId: null }));
    if (entryId) {
      setMade((m) => new Map(m).set(key, entryId));
      setTaps((t) => new Map(t).set(entryId, true));
    } else {
      setError(DIDNT_SAVE);
    }
    setAdding((s) => new Set([...s].filter((k) => k !== key)));
  };

  return (
    <Dialog titleId="add-to-shelf-title" onClose={onClose} className="max-w-lg gap-4 pt-5 sm:px-6 sm:pt-6 sm:pb-6">
      <div className="flex items-start justify-between gap-3">
        <h2 id="add-to-shelf-title" className="min-w-0 self-center font-display text-xl font-semibold break-words text-ink">
          Add to {shelf.name}
        </h2>
        <DialogClose onClick={onClose} />
      </div>
      <Input
        type="search"
        value={query}
        onChange={(e) => setQuery(e.target.value)}
        placeholder="Title, author or ISBN"
        aria-label={`Search for books to add to ${shelf.name}`}
        autoFocus
        autoComplete="off"
        enterKeyHint="search"
        className="shrink-0"
      />
      {error && <Alert tone="danger">{error}</Alert>}
      {/* The same height whatever it holds, so the box doesn't move under your fingers as you type. */}
      <div className="-mx-1 flex h-[60dvh] min-h-0 flex-col gap-5 overflow-y-auto overscroll-contain px-1 sm:h-[26rem]">
        {failed && (
          <div className="flex flex-wrap items-center justify-between gap-3">
            <ErrorText>Couldn&apos;t load your library.</ErrorText>
            <Button size="sm" variant="secondary" onClick={retry}>
              Try again
            </Button>
          </div>
        )}
        {mine.length > 0 && (
          <Group title="In your library">
            {mine.map((e) => (
              <Row
                key={e.id}
                title={e.book.title}
                authors={e.book.authors}
                cover={e.book.cover}
                facts={[e.book.authors.join(", "), LIBRARY_STATUS_LABELS[e.status]]}
                on={isOn(e.id)}
                onTap={() => void tap(e.id)}
              />
            ))}
          </Group>
        )}
        {others.length > 0 && (
          <Group title="More books">
            {others.map((book) => {
              const key = keyOf(book);
              const entryId = made.get(key);
              return (
                <Row
                  key={key}
                  title={book.title}
                  authors={book.authors}
                  cover={book.coverUrl}
                  facts={[book.authors.join(", "), book.publishedYear]}
                  note={(entryId && !book.shelf ? "On Want to read too" : knownLabel(book)) ?? undefined}
                  on={!!entryId && isOn(entryId)}
                  busy={adding.has(key)}
                  onTap={() => void (entryId ? tap(entryId) : addNew(book))}
                />
              );
            })}
          </Group>
        )}
        <p role="status" className="text-sm text-ink-muted empty:hidden">
          {!library && !failed
            ? "Loading your library…"
            : !typed
              ? library && mine.length === 0
                ? "Every book in your library is on this shelf. Search for a new one."
                : ""
              : nothing
                ? "No books match. Try fewer words."
                : search.status === "error"
                  ? "Book search isn't responding. Try again in a moment."
                  : search.status !== "done" && others.length === 0
                    ? "Searching…"
                    : ""}
        </p>
        {others.some((b) => b.googleBooksId) && (
          <p className="text-xs text-ink-faint">
            Some results powered by{" "}
            <a href="https://books.google.com" target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink-muted">
              Google
            </a>
            .
          </p>
        )}
      </div>
    </Dialog>
  );
}

function Group({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <section>
      <h3 className="text-sm font-semibold text-ink-muted">{title}</h3>
      <ul className="flex flex-col divide-y divide-line">{children}</ul>
    </section>
  );
}

function Row({
  title,
  authors,
  cover,
  facts,
  note,
  on,
  busy = false,
  onTap,
}: {
  title: string;
  authors: string[];
  cover: string | null;
  facts: (string | number | null | undefined)[];
  note?: string;
  on: boolean;
  busy?: boolean;
  onTap: () => void;
}) {
  return (
    <li className="flex items-center gap-3 py-2.5">
      <BookCover title={title} authors={authors} src={cover} className="w-10 shrink-0" />
      <span className="flex min-w-0 flex-1 flex-col">
        <span className="line-clamp-2 font-medium text-ink">{title}</span>
        <span className="truncate text-sm text-ink-muted">{facts.filter(Boolean).join(" · ")}</span>
        {note && <span className="text-xs font-medium text-ink">{note}</span>}
      </span>
      <Button size="sm" variant={on ? "primary" : "secondary"} disabled={busy} onClick={onTap} aria-label={on ? `Added. Take ${title} off this shelf` : `Add ${title}`}>
        {busy ? "Adding…" : on ? "Added" : "Add"}
      </Button>
    </li>
  );
}
