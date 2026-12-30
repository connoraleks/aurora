"use client";

import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { addBooksToShelfAction, addCandidateToShelfAction, shelfPicksAction, takeOffShelfAction } from "@/app/(app)/shelf/actions";
import { BookBox, catalogPick, GoogleBooksCredit, PickList, PickRow, SearchSays, useBookSearch } from "@/components/find-book";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogClose } from "@/components/ui/dialog";
import { ErrorText } from "@/components/ui/error-text";
import { themeRoot } from "@/components/ui/theme-root";
import { libraryPicks, type ShelfPick } from "@/domain/add-to-shelf";
import { candidateKey, type BookCandidate } from "@/domain/book-search";
import { bookKey, LIBRARY_STATUS_LABELS, withoutShown } from "@/domain/search";
import { DIDNT_SAVE } from "@/domain/shelve";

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

  const search = useBookSearch(query);
  const mine = libraryPicks(query, library ?? [], { opened, fromCatalog: new Set(made.values()) });
  const others = withoutShown(search.books, mine.map((e) => bookKey(e.book.title, e.book.authors[0]))).slice(0, CATALOG_SHOWN);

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
    const key = candidateKey(book);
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
      <BookBox value={query} onChange={(e) => setQuery(e.target.value)} aria-label={`Search for books to add to ${shelf.name}`} autoFocus className="shrink-0" />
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
          <PickList title="In your library">
            {mine.map((e) => (
              <PickRow
                key={e.id}
                book={e.book}
                line={[e.book.authors.join(", "), LIBRARY_STATUS_LABELS[e.status]].filter(Boolean).join(" · ")}
                {...onOff(e.book.title, isOn(e.id))}
                onPick={() => void tap(e.id)}
              />
            ))}
          </PickList>
        )}
        {others.length > 0 && (
          <PickList title="More books">
            {others.map((book) => {
              const key = candidateKey(book);
              const entryId = made.get(key);
              const pick = catalogPick(book);
              return (
                <PickRow
                  key={key}
                  {...pick}
                  note={entryId && !book.shelf ? "On Want to read too" : pick.note}
                  {...onOff(book.title, !!entryId && isOn(entryId))}
                  busy={adding.has(key)}
                  onPick={() => void (entryId ? tap(entryId) : addNew(book))}
                />
              );
            })}
          </PickList>
        )}
        {library || failed ? (
          <SearchSays search={search} found={others.length} listed={mine.length + others.length} idle={library && mine.length === 0 && "Every book in your library is on this shelf. Search for a new one."} />
        ) : (
          <p role="status" className="text-sm text-ink-muted">
            Loading your library…
          </p>
        )}
        <GoogleBooksCredit books={others} />
      </div>
    </Dialog>
  );
}

/** A row that puts a book on the shelf, or takes it off again. */
const onOff = (title: string, on: boolean) => (on ? { on, action: "Added", label: `Added. Take ${title} off this shelf` } : { on });
