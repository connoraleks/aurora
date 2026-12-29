"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useRef, useState, useTransition } from "react";
import { undoShelfMoveAction, updateShelfAction } from "@/app/(app)/books/actions";
import { bookMenuStateAction, candidateMenuStateAction, quickLendAction, quickRemoveAction } from "@/app/(app)/books/menu-actions";
import { toggleShelfBookAction, unstackBooksAction } from "@/app/(app)/shelf/actions";
import { MakeShelfForm } from "@/components/shelf-forms";
import { ShelfDialog } from "@/components/shelf-menu";
import { HoldMenu, MenuDivider, menuHeadingClass, menuItemClass } from "@/components/ui/hold-menu";
import { Forward } from "@/components/ui/menu-icons";
import { PendingButton } from "@/components/ui/pending-button";
import { showNote } from "@/components/ui/note";
import { save } from "@/components/ui/save-form";
import { useQuickShelve, type QuickList } from "@/components/use-quick-shelve";
import type { BookCandidate } from "@/domain/book-search";
import { LENDING_COPY, type LendMenu } from "@/domain/lending";
import { cn } from "@/lib/cn";

const STATUSES = [
  ["reading", "Reading now"],
  ["want_to_read", "Want to read"],
  ["finished", "Read"],
  ["did_not_finish", "Didn't finish"],
] as const;

export interface BookMenuShelf {
  id: string;
  name: string;
  on: boolean;
}

/** A friend a book can be given to (src/domain/give-a-book.ts). */
export interface GiftFriend {
  username: string;
  firstName: string;
}

/** What the menu shows for a book: your copy (null when it isn't in your library) and your shelves. */
export interface BookMenuState {
  entry: {
    id: string;
    status: string;
    inStack: boolean;
    /** Lending your copy to a friend. Null when the copy is a friend's. */
    lend: LendMenu | null;
  } | null;
  shelves: BookMenuShelf[];
}

/**
 * The menu behind a book, wherever its cover or row shows: right-click it, hold it on a touch
 * screen, or use its ⋯ button (shown on hover, keyboard focus and, on big covers, touch
 * screens). A book in your library can be logged, finished, moved, shelved, re-covered,
 * recommended, lent to a friend, shared or removed without opening it; any other book can be added (to
 * read, as being read or as read already, or onto a shelf), recommended or shared. On a friend's bookcase, a book they want to read can also be given to them. Mirrors the iPhone app's long-press menu (ios/Aurora/Shelf/BookMenu.swift).
 *
 * Your Library passes what it already knows (`known`); everywhere else the menu asks when it
 * opens (bookMenuStateAction), so pages don't carry your copy and shelves for every cover.
 */
export function BookMenu({
  bookId: ready,
  candidate,
  title,
  known,
  giveTo,
  onAdded,
  compact = false,
  row = false,
  children,
  className,
}: {
  /** The book's id, or null for one found in a catalog that has no page here yet (`candidate`). */
  bookId: string | null;
  /** What the catalog said about it: it gets its entry when the menu opens. */
  candidate?: BookCandidate;
  title: string;
  /** Your copy and shelves, when the page has them (your Library, an empty series slot). */
  known?: BookMenuState;
  /** The friend who wants to read this book, on their bookcase: adds "Give to Priya". */
  giveTo?: GiftFriend;
  /** It went in your library from here. */
  onAdded?: (bookId: string, list: QuickList) => void;
  /**
   * A cover too small for the ⋯ button (a spine, a row's thumbnail, a line of text): the button
   * shows only for the keyboard. Right-click and a long press still open the menu.
   */
  compact?: boolean;
  /**
   * The book is a row of a list, not a cover: the ⋯ button ends where the row's divider ends
   * and starts level with the title, instead of sitting 6px inside a cover's corner. "middle"
   * puts it halfway down the row, where a list has its + and chevrons.
   */
  row?: boolean | "middle";
  children: React.ReactNode;
  className?: string;
}) {
  const router = useRouter();
  // The Library's own pages are redrawn by the actions themselves; any other page is asked to.
  const elsewhere = !usePathname().startsWith("/shelf");
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [copied, setCopied] = useState(false);
  const [naming, setNaming] = useState(false);
  const focusBack = useRef<() => void>(null);
  const [loaded, setLoaded] = useState<BookMenuState | null>(null);
  const [made, setMade] = useState<string | null>(null);
  const [failed, setFailed] = useState(false);
  const bookId = ready ?? made;
  const shelve = useQuickShelve(bookId, onAdded);
  const state = known ?? loaded;
  const entry = state?.entry ?? null;

  function fresh() {
    setConfirmRemove(false);
    setCopied(false);
    shelve.reset();
    if (known) return;
    setLoaded(null);
    setFailed(false);
    if (bookId) bookMenuStateAction(bookId).then(setLoaded, () => setLoaded({ entry: null, shelves: [] }));
    else if (candidate)
      candidateMenuStateAction(candidate)
        .then((found) => {
          if (!found) return setFailed(true);
          setMade(found.bookId);
          setLoaded(found.state);
        })
        .catch(() => setFailed(true));
  }

  async function share(close: () => void) {
    const url = `${window.location.origin}/books/${bookId}`;
    if (navigator.share) {
      await navigator.share({ title, url }).catch(() => {});
      close();
    } else {
      await navigator.clipboard?.writeText(url).catch(() => {});
      setCopied(true);
    }
  }

  function named() {
    setNaming(false);
    // The menu row that opened it is gone: the keyboard's place goes back to the book's ⋯ button.
    requestAnimationFrame(() => focusBack.current?.());
  }

  async function moved(fd: FormData) {
    // The menu is on its way out: the note at the foot of the window says how it went, with Undo.
    if ((await save(() => updateShelfAction(fd), undoShelfMoveAction)) && elsewhere) router.refresh();
  }

  const hidden = entry && (
    <>
      <input type="hidden" name="shelfId" value={entry.id} />
      <input type="hidden" name="bookId" value={bookId ?? ""} />
    </>
  );

  return (
    <>
      <HoldMenu
        title={title}
        onOpen={fresh}
        busy={!state && !failed}
        compact={compact}
        row={row}
        className={className}
        items={(close, back) => (
          <>
            {!state || !bookId ? (
              <p className="px-3 py-1.5 text-sm text-ink-muted" role="status">
                {failed ? "Couldn't look this book up. Try again in a moment." : "Checking your library…"}
              </p>
            ) : entry ? (
              <>
                {entry.status !== "finished" ? (
                  <>
                    <Link role="menuitem" href={`/books/${bookId}#log`} className={menuItemClass}>
                      Log progress
                    </Link>
                    <form action={moved} onSubmit={() => setTimeout(close, 400)}>
                      {hidden}
                      <input type="hidden" name="status" value="finished" />
                      <PendingButton role="menuitem" type="submit" className={menuItemClass}>
                        Finished it today
                      </PendingButton>
                    </form>
                  </>
                ) : (
                  <Link role="menuitem" href={`/books/${bookId}#log`} className={menuItemClass}>
                    Change finish date…
                  </Link>
                )}

                <p className={menuHeadingClass}>Move to</p>
                <form action={moved} onSubmit={() => setTimeout(close, 400)}>
                  {hidden}
                  {STATUSES.map(([value, label]) =>
                    value === entry.status ? (
                      <span key={value} className={cn(menuItemClass, "pointer-events-none text-ink-muted")}>
                        {label} <span aria-hidden>✓</span>
                      </span>
                    ) : value === "finished" ? (
                      <Link key={value} role="menuitem" href={`/books/${bookId}#log`} className={menuItemClass}>
                        Read…
                      </Link>
                    ) : (
                      <PendingButton key={value} role="menuitem" type="submit" name="status" value={value} className={menuItemClass}>
                        {label}
                      </PendingButton>
                    ),
                  )}
                </form>

                <p className={menuHeadingClass}>Shelves</p>
                {state.shelves.map((s) => (
                  <form
                    key={s.id}
                    action={async (fd) => {
                      if (!(await save(() => toggleShelfBookAction(fd)))) return;
                      if (elsewhere) router.refresh();
                      // Asked for when it opened: show the change here too.
                      setLoaded((now) => now && { ...now, shelves: now.shelves.map((x) => (x.id === s.id ? { ...x, on: !s.on } : x)) });
                    }}
                  >
                    <input type="hidden" name="shelfId" value={s.id} />
                    <input type="hidden" name="entryId" value={entry.id} />
                    <input type="hidden" name="bookId" value={bookId} />
                    <input type="hidden" name="on" value={String(!s.on)} />
                    <PendingButton role="menuitemcheckbox" aria-checked={s.on} type="submit" className={menuItemClass}>
                      <span className="truncate">{s.name}</span>
                      {s.on && <span aria-hidden>✓</span>}
                    </PendingButton>
                  </form>
                ))}
                <button
                  role="menuitem"
                  type="button"
                  onClick={() => {
                    focusBack.current = back;
                    close();
                    setNaming(true);
                  }}
                  className={menuItemClass}
                >
                  New shelf…
                </button>

                <MenuDivider />
                {entry.inStack && (
                  <form
                    action={async (fd) => {
                      await unstackBooksAction(fd);
                      if (elsewhere) router.refresh();
                      close();
                    }}
                  >
                    <input type="hidden" name="entryIds" value={JSON.stringify([entry.id])} />
                    <PendingButton role="menuitem" type="submit" className={menuItemClass}>
                      Take out of stack
                    </PendingButton>
                  </form>
                )}
                <Link role="menuitem" href={`/books/${bookId}/cover`} className={menuItemClass}>
                  Choose cover art
                </Link>
              </>
            ) : (
              <>
                <button role="menuitem" type="button" disabled={shelve.busy} onClick={() => shelve.add("want_to_read", close)} className={menuItemClass}>
                  Want to read
                </button>
                <button role="menuitem" type="button" disabled={shelve.busy} onClick={() => shelve.add("reading", close)} className={menuItemClass}>
                  Reading now
                </button>
                <button role="menuitem" type="button" disabled={shelve.busy} onClick={() => shelve.add("finished", close)} className={menuItemClass}>
                  Read
                </button>
                {state.shelves.length > 0 && <p className={menuHeadingClass}>Add to a shelf</p>}
                {state.shelves.map((s) => (
                  <button key={s.id} role="menuitem" type="button" disabled={shelve.busy} onClick={() => shelve.addToShelf(s, close)} className={menuItemClass}>
                    <span className="truncate">{s.name}</span>
                  </button>
                ))}
                {shelve.status && (
                  <p className="px-3 py-1 text-sm text-ink-muted" role="status">
                    {shelve.status}
                  </p>
                )}
                <MenuDivider />
              </>
            )}
            {state && bookId && (
              <>
                <Link role="menuitem" href={`/books/${bookId}#friends`} className={menuItemClass}>
                  Recommend to a friend
                </Link>
                {candidate && !entry && (
                  <Link role="menuitem" href={`/books/${bookId}`} className={menuItemClass}>
                    See the book
                  </Link>
                )}
                {entry?.lend && <LendItem entryId={entry.id} bookId={bookId} lend={entry.lend} close={close} />}
                {giveTo && (
                  <Link role="menuitem" href={`/books/${bookId}/give/${giveTo.username}`} className={menuItemClass}>
                    Give to {giveTo.firstName}
                  </Link>
                )}
                <button role="menuitem" type="button" onClick={() => share(close)} className={menuItemClass}>
                  {copied ? "Link copied" : "Share"}
                </button>
              </>
            )}
            {entry &&
              (confirmRemove ? (
                <form
                  action={async (fd) => {
                    if (await save(() => quickRemoveAction(fd))) close();
                  }}
                  className="flex items-center gap-2 px-3 py-1.5"
                >
                  <input type="hidden" name="shelfId" value={entry.id} />
                  <span className="flex-1 text-sm text-ink-muted">Remove with its history?</span>
                  <PendingButton role="menuitem" type="submit" className="rounded-full bg-danger px-3 py-1 text-sm font-medium text-bg">
                    Remove
                  </PendingButton>
                </form>
              ) : (
                <button role="menuitem" type="button" onClick={() => setConfirmRemove(true)} className={cn(menuItemClass, "text-danger")}>
                  Remove from library
                </button>
              ))}
          </>
        )}
      >
        {children}
      </HoldMenu>
      {naming && entry && bookId && (
        <ShelfDialog title="New shelf" onClose={named}>
          <MakeShelfForm
            entryId={entry.id}
            bookId={bookId}
            onSaved={({ ok }) => {
              named();
              if (ok) showNote({ text: ok });
              if (elsewhere) router.refresh();
            }}
            onCancel={named}
          />
        </ShelfDialog>
      )}
    </>
  );
}

/**
 * "Lend this copy": one press puts it on the lending shelf. Once it's there, or out with a
 * friend, the same row says so and goes to the book's own Lend row, with everything about it.
 * Undo takes it back off right after, like the iPhone app's.
 */
function LendItem({ entryId, bookId, lend, close }: { entryId: string; bookId: string; lend: LendMenu; close: () => void }) {
  const router = useRouter();
  const [note, setNote] = useState<string | null>(null);
  // What was done here since it opened, ahead of the page's own answer.
  const [lent, setLent] = useState<boolean | null>(null);
  const [saving, start] = useTransition();
  const row = useRef<HTMLButtonElement>(null);
  const on = lent ?? lend.on;

  function press() {
    if (saving) return;
    if (on) {
      router.push(`/books/${bookId}#lend`);
      close();
      return;
    }
    start(async () => {
      const { error, hidden } = await quickLendAction(entryId, bookId, true);
      setLent(error ? null : true);
      setNote(error ?? (hidden ? LENDING_COPY.lentHidden : LENDING_COPY.lentNow));
    });
  }

  function undo() {
    if (saving) return;
    // The button goes away with the note: the keyboard's place moves up to the row.
    row.current?.focus();
    start(async () => {
      const { error } = await quickLendAction(entryId, bookId, false);
      setLent(!!error);
      setNote(error ?? null);
    });
  }

  return (
    <>
      {/* Never disabled: it keeps the keyboard's place while it saves and turns into the way there. */}
      <button ref={row} role="menuitem" type="button" aria-busy={saving} onClick={press} className={menuItemClass}>
        <span className="flex min-w-0 flex-col">
          Lend this copy
          {on && !note && <span className="text-xs text-ink-muted">{lend.value}</span>}
        </span>
        {on && <Forward />}
      </button>
      {(note || saving) && (
        <div className="flex items-center gap-2 px-3 pb-1">
          <p className="flex-1 text-xs text-ink-muted" role="status">
            {saving ? "Saving…" : note}
          </p>
          {lent && !saving && (
            <button role="menuitem" type="button" onClick={undo} className="shrink-0 rounded-lg px-2 py-1.5 text-xs font-semibold text-accent hover:bg-surface-sunken focus-visible:bg-surface-sunken">
              Undo
            </button>
          )}
        </div>
      )}
    </>
  );
}
