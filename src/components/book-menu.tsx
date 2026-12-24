"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useId, useState, useTransition } from "react";
import { updateShelfAction } from "@/app/(app)/books/actions";
import { bookMenuStateAction, quickRemoveAction, quickShelveAction } from "@/app/(app)/books/menu-actions";
import { toggleShelfBookAction, unstackBooksAction } from "@/app/(app)/shelf/actions";
import { PendingButton } from "@/components/ui/pending-button";
import { useFloatingMenu } from "@/components/ui/use-floating-menu";
import { holdMenuClass, useHoldMenu } from "@/components/ui/use-hold-menu";
import { cn } from "@/lib/cn";

const STATUSES = [
  ["reading", "Reading now"],
  ["want_to_read", "Want to read"],
  ["finished", "Read"],
  ["did_not_finish", "Didn't finish"],
] as const;

export const menuItemClass =
  "flex w-full items-center justify-between gap-3 rounded-lg px-3 py-1.5 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 disabled:opacity-50";
export const menuHeadingClass = "px-3 pt-2 pb-1 text-xs font-medium uppercase tracking-wide text-ink-faint";

export interface BookMenuShelf {
  id: string;
  name: string;
  on: boolean;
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
 * or shared. Mirrors the iPhone app's long-press menu (ios/Aurora/Shelf/BookMenu.swift).
 *
 * Your Library passes what it already knows (`known`); everywhere else the menu asks when it
 * opens (bookMenuStateAction), so pages don't carry your copy and shelves for every cover.
 */
export function BookMenu({
  bookId,
  title,
  known,
  compact = false,
  row = false,
  children,
  className,
}: {
  bookId: string;
  title: string;
  /** Your copy and shelves, when the page has them (your Library, an empty series slot). */
  known?: BookMenuState;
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
  const [added, setAdded] = useState<string | null>(null);
  const [adding, startAdding] = useTransition();
  const { open, menu, button, close, ...floating } = useFloatingMenu(260);
  const menuId = useId();
  const holdProps = useHoldMenu((x, y) => {
    fresh();
    floating.openAt(x, y);
  });
  const state = known ?? loaded;
  const entry = state?.entry ?? null;

  function fresh() {
    setConfirmRemove(false);
    setCopied(false);
    setAdded(null);
    if (!known) {
      setLoaded(null);
      bookMenuStateAction(bookId).then(setLoaded, () => setLoaded({ entry: null, shelves: [] }));
    }
  }

  async function share() {
    const url = `${window.location.origin}/books/${bookId}`;
    if (navigator.share) {
      await navigator.share({ title, url }).catch(() => {});
      close();
    } else {
      await navigator.clipboard?.writeText(url).catch(() => {});
      setCopied(true);
    }
  }

  function add(status: "want_to_read" | "reading", label: string) {
    startAdding(async () => {
      const { ok } = await quickShelveAction(bookId, status);
      setAdded(ok ? `Added to ${label}` : "Couldn't add it. Try again.");
      if (ok) window.setTimeout(close, 900);
    });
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
    <div className={cn("group/menu relative", holdMenuClass, className)} {...holdProps}>
      {children}
      <button
        ref={button}
        type="button"
        data-menu-button
        onClick={() => {
          fresh();
          floating.openUnderButton();
        }}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        title={`More for ${title}`}
        className={cn(
          // `absolute!`: on touch screens globals.css makes every button relative.
          "absolute! z-10 grid size-8 place-items-center rounded-full bg-black/55 text-white backdrop-blur transition-opacity",
          compact
            ? // Out of the pointer's way until the keyboard reaches it: unseen, it must not take a tap meant for the book.
              "pointer-events-none top-1.5 left-1/2 -translate-x-1/2 opacity-0 focus-visible:pointer-events-auto focus-visible:opacity-100"
            : cn(
                row ? "top-3 right-0" : "top-1.5 right-1.5",
                "opacity-0 group-hover/menu:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-100",
              ),
          // Open from a right-click or a hold, a small cover keeps it out of sight.
          open && !compact && "opacity-100",
        )}
      >
        <MoreDots />
        <span className="sr-only">More for {title}</span>
      </button>

      {open && (
        <div
          ref={menu}
          id={menuId}
          role="menu"
          aria-label={title}
          aria-busy={!state}
          className="glass fixed z-50 bg-surface-raised max-h-[calc(100dvh-16px)] w-[260px] overflow-y-auto rounded-2xl p-1.5 shadow-xl animate-pop-in"
        >
          <p className="truncate px-3 pt-1.5 pb-1 font-display text-base font-semibold text-ink">{title}</p>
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

              <div className="my-1 border-t border-line" />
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
              <button role="menuitem" type="button" disabled={adding || !!added} onClick={() => add("want_to_read", "Want to read")} className={menuItemClass}>
                Want to read
              </button>
              <button role="menuitem" type="button" disabled={adding || !!added} onClick={() => add("reading", "Reading now")} className={menuItemClass}>
                Start reading
              </button>
              {(adding || added) && (
                <p className="px-3 py-1 text-sm text-ink-muted" role="status">
                  {added ?? "Adding…"}
                </p>
              )}
              <div className="my-1 border-t border-line" />
            </>
          )}
          {state && (
            <>
              <Link role="menuitem" href={`/books/${bookId}#friends`} className={menuItemClass}>
                Recommend to a friend
              </Link>
              <button role="menuitem" type="button" onClick={share} className={menuItemClass}>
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
                <PendingButton role="menuitem" type="submit" className="rounded-full bg-danger px-3 py-1 text-sm font-medium text-white">
                  Remove
                </PendingButton>
              </form>
            ) : (
              <button role="menuitem" type="button" onClick={() => setConfirmRemove(true)} className={cn(menuItemClass, "text-danger")}>
                Remove from library
              </button>
            ))}
        </div>
      )}
    </div>
  );
}

export function MoreDots() {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="currentColor">
      <circle cx="4" cy="10" r="1.7" />
      <circle cx="10" cy="10" r="1.7" />
      <circle cx="16" cy="10" r="1.7" />
    </svg>
  );
}
