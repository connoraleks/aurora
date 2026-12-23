"use client";

import Link from "next/link";
import { useId, useState } from "react";
import { removeFromShelfAction, updateShelfAction } from "@/app/(app)/books/actions";
import { toggleShelfBookAction, unstackBooksAction } from "@/app/(app)/shelf/actions";
import { PendingButton } from "@/components/ui/pending-button";
import { useFloatingMenu } from "@/components/ui/use-floating-menu";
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

/**
 * The menu behind a book on your own Library: right-click a cover (or its ⋯ button, shown on
 * hover, keyboard focus and touch screens) to log, finish, move, shelve, re-cover, share or
 * remove it without opening the book. Mirrors the iPhone app's long-press menu
 * (ios/Aurora/Shelf/BookMenu.swift).
 */
export function BookMenu({
  entryId,
  bookId,
  title,
  status,
  shelves,
  inStack = false,
  compact = false,
  children,
  className,
}: {
  entryId: string;
  bookId: string;
  title: string;
  status: string;
  /** In a stack: offer "Take out of stack". */
  inStack?: boolean;
  shelves: BookMenuShelf[];
  /** A book too narrow for the ⋯ button (a spine): it shows only for the keyboard; right-click still opens the menu. */
  compact?: boolean;
  children: React.ReactNode;
  className?: string;
}) {
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [copied, setCopied] = useState(false);
  const { open, menu, button, close, ...floating } = useFloatingMenu(260);
  const menuId = useId();

  function fresh() {
    setConfirmRemove(false);
    setCopied(false);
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

  const hidden = (
    <>
      <input type="hidden" name="shelfId" value={entryId} />
      <input type="hidden" name="bookId" value={bookId} />
    </>
  );

  return (
    <div
      className={cn("group/menu relative", className)}
      onContextMenu={(event) => {
        event.preventDefault();
        fresh();
        floating.openAt(event.clientX, event.clientY);
      }}
    >
      {children}
      <button
        ref={button}
        type="button"
        onClick={() => {
          fresh();
          floating.openUnderButton();
        }}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        title={`More for ${title}`}
        className={cn(
          "absolute z-10 grid size-8 place-items-center rounded-full bg-black/55 text-white backdrop-blur transition-opacity",
          compact
            ? "top-1.5 left-1/2 -translate-x-1/2 opacity-0 focus-visible:opacity-100"
            : "top-1.5 right-1.5 opacity-0 group-hover/menu:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-100",
          open && "opacity-100",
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
          className="glass fixed z-50 bg-surface-raised max-h-[calc(100dvh-16px)] w-[260px] overflow-y-auto rounded-2xl p-1.5 shadow-xl"
        >
          <p className="truncate px-3 pt-1.5 pb-1 font-display text-base font-semibold text-ink">{title}</p>
          {status !== "finished" ? (
            <>
              <Link role="menuitem" href={`/books/${bookId}#log`} className={menuItemClass}>
                Log progress
              </Link>
              <form action={updateShelfAction} onSubmit={() => setTimeout(close, 400)}>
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
          <form action={updateShelfAction} onSubmit={() => setTimeout(close, 400)}>
            {hidden}
            {STATUSES.map(([value, label]) =>
              value === status ? (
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
          {shelves.length === 0 && <p className="px-3 py-1 text-sm text-ink-muted">No shelves yet. Make one with “New shelf”.</p>}
          {shelves.map((s) => (
            <form key={s.id} action={toggleShelfBookAction}>
              <input type="hidden" name="shelfId" value={s.id} />
              <input type="hidden" name="entryId" value={entryId} />
              <input type="hidden" name="bookId" value={bookId} />
              <input type="hidden" name="on" value={String(!s.on)} />
              <PendingButton role="menuitemcheckbox" aria-checked={s.on} type="submit" className={menuItemClass}>
                <span className="truncate">{s.name}</span>
                {s.on && <span aria-hidden>✓</span>}
              </PendingButton>
            </form>
          ))}

          <div className="my-1 border-t border-line" />
          {inStack && (
            <form
              action={async (fd) => {
                await unstackBooksAction(fd);
                close();
              }}
            >
              <input type="hidden" name="entryIds" value={JSON.stringify([entryId])} />
              <PendingButton role="menuitem" type="submit" className={menuItemClass}>
                Take out of stack
              </PendingButton>
            </form>
          )}
          <Link role="menuitem" href={`/books/${bookId}/cover`} className={menuItemClass}>
            Choose cover art
          </Link>
          <button role="menuitem" type="button" onClick={share} className={menuItemClass}>
            {copied ? "Link copied" : "Share"}
          </button>
          {confirmRemove ? (
            <form action={removeFromShelfAction} className="flex items-center gap-2 px-3 py-1.5">
              <input type="hidden" name="shelfId" value={entryId} />
              <span className="flex-1 text-sm text-ink-muted">Remove with its history?</span>
              <PendingButton role="menuitem" type="submit" className="rounded-full bg-danger px-3 py-1 text-sm font-medium text-white">
                Remove
              </PendingButton>
            </form>
          ) : (
            <button role="menuitem" type="button" onClick={() => setConfirmRemove(true)} className={cn(menuItemClass, "text-danger")}>
              Remove from library
            </button>
          )}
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
