"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useState } from "react";
import { updateShelfAction } from "@/app/(app)/books/actions";
import { bookMenuStateAction, quickRemoveAction } from "@/app/(app)/books/menu-actions";
import { toggleShelfBookAction, unstackBooksAction } from "@/app/(app)/shelf/actions";
import { HoldMenu, MenuDivider, menuHeadingClass, menuItemClass } from "@/components/ui/hold-menu";
import { PendingButton } from "@/components/ui/pending-button";
import { useQuickShelve } from "@/components/use-quick-shelve";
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
  entry: { id: string; status: string; inStack: boolean } | null;
  shelves: BookMenuShelf[];
}

/**
 * The menu behind a book, wherever its cover or row shows: right-click it, hold it on a touch
 * screen, or use its ⋯ button (shown on hover, keyboard focus and, on big covers, touch
 * screens). A book in your library can be logged, finished, moved, shelved, re-covered,
 * recommended, shared or removed without opening it; any other book can be added, recommended
 * or shared. On a friend's bookcase, a book they want to read can also be given to them. Mirrors the iPhone app's long-press menu (ios/Aurora/Shelf/BookMenu.swift).
 *
 * Your Library passes what it already knows (`known`); everywhere else the menu asks when it
 * opens (bookMenuStateAction), so pages don't carry your copy and shelves for every cover.
 */
export function BookMenu({
  bookId,
  title,
  known,
  giveTo,
  compact = false,
  row = false,
  children,
  className,
}: {
  bookId: string;
  title: string;
  /** Your copy and shelves, when the page has them (your Library, an empty series slot). */
  known?: BookMenuState;
  /** The friend who wants to read this book, on their bookcase: adds "Give to Priya". */
  giveTo?: GiftFriend;
  /**
   * A cover too small for the ⋯ button (a spine, a row's thumbnail, a line of text): the button
   * shows only for the keyboard. Right-click and a long press still open the menu.
   */
  compact?: boolean;
  /**
   * The book is a row of a list, not a cover: the ⋯ button ends where the row's divider ends
   * and starts level with the title, instead of sitting 6px inside a cover's corner.
   */
  row?: boolean;
  children: React.ReactNode;
  className?: string;
}) {
  const router = useRouter();
  // The Library's own pages are redrawn by the actions themselves; any other page is asked to.
  const elsewhere = !usePathname().startsWith("/shelf");
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [copied, setCopied] = useState(false);
  const [loaded, setLoaded] = useState<BookMenuState | null>(null);
  const shelve = useQuickShelve(bookId);
  const state = known ?? loaded;
  const entry = state?.entry ?? null;

  function fresh() {
    setConfirmRemove(false);
    setCopied(false);
    shelve.reset();
    if (!known) {
      setLoaded(null);
      bookMenuStateAction(bookId).then(setLoaded, () => setLoaded({ entry: null, shelves: [] }));
    }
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

  async function moved(fd: FormData) {
    await updateShelfAction(fd);
    if (elsewhere) router.refresh();
  }

  const hidden = entry && (
    <>
      <input type="hidden" name="shelfId" value={entry.id} />
      <input type="hidden" name="bookId" value={bookId} />
    </>
  );

  return (
    <HoldMenu
      title={title}
      onOpen={fresh}
      busy={!state}
      compact={compact}
      row={row}
      className={className}
      items={(close) => (
        <>
          {!state ? (
            <p className="px-3 py-1.5 text-sm text-ink-muted" role="status">
              Checking your library…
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
              {state.shelves.length === 0 && <p className="px-3 py-1 text-sm text-ink-muted">No shelves yet. Make one with “New shelf”.</p>}
              {state.shelves.map((s) => (
                <form
                  key={s.id}
                  action={async (fd) => {
                    await toggleShelfBookAction(fd);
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
                Start reading
              </button>
              {shelve.status && (
                <p className="px-3 py-1 text-sm text-ink-muted" role="status">
                  {shelve.status}
                </p>
              )}
              <MenuDivider />
            </>
          )}
          {state && (
            <>
              <Link role="menuitem" href={`/books/${bookId}#friends`} className={menuItemClass}>
                Recommend to a friend
              </Link>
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
                  await quickRemoveAction(fd);
                  close();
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
  );
}
