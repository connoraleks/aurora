"use client";

import Link from "next/link";
import { useEffect, useId, useRef, useState } from "react";
import { removeFromShelfAction, updateShelfAction } from "@/app/(app)/books/actions";
import { toggleShelfBookAction, unstackBooksAction } from "@/app/(app)/shelf/actions";
import { PendingButton } from "@/components/ui/pending-button";
import { useMenuKeys } from "@/components/ui/use-menu-keys";
import { cn } from "@/lib/cn";

const STATUSES = [
  ["reading", "Reading now"],
  ["want_to_read", "Want to read"],
  ["finished", "Read"],
  ["did_not_finish", "Didn't finish"],
] as const;

const itemClass =
  "flex w-full items-center justify-between gap-3 rounded-lg px-3 py-1.5 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 disabled:opacity-50";
const headingClass = "px-3 pt-2 pb-1 text-xs font-medium uppercase tracking-wide text-ink-faint";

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
  const [at, setAt] = useState<{ x: number; y: number } | null>(null);
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [copied, setCopied] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const menu = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const menuId = useId();
  const open = at !== null;
  useMenuKeys(menu, open);

  function openAt(x: number, y: number) {
    // Keep the menu on screen (it's about 260 x 420).
    const w = 260;
    const h = Math.min(440, window.innerHeight - 16);
    setAt({ x: Math.max(8, Math.min(x, window.innerWidth - w - 8)), y: Math.max(8, Math.min(y, window.innerHeight - h - 8)) });
    setConfirmRemove(false);
    setCopied(false);
  }

  function close() {
    setAt(null);
  }

  useEffect(() => {
    if (!open) return;
    function onPointer(event: PointerEvent) {
      if (!menu.current?.contains(event.target as Node)) close();
    }
    function onKey(event: KeyboardEvent) {
      if (event.key === "Escape") {
        close();
        button.current?.focus();
      }
    }
    document.addEventListener("pointerdown", onPointer);
    document.addEventListener("keydown", onKey);
    window.addEventListener("scroll", close, { passive: true });
    window.addEventListener("resize", close);
    return () => {
      document.removeEventListener("pointerdown", onPointer);
      document.removeEventListener("keydown", onKey);
      window.removeEventListener("scroll", close);
      window.removeEventListener("resize", close);
    };
  }, [open]);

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
      ref={root}
      className={cn("group/menu relative", className)}
      onContextMenu={(event) => {
        event.preventDefault();
        openAt(event.clientX, event.clientY);
      }}
    >
      {children}
      <button
        ref={button}
        type="button"
        onClick={(event) => {
          const r = event.currentTarget.getBoundingClientRect();
          openAt(r.right - 260, r.bottom + 6);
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
        <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="currentColor">
          <circle cx="4" cy="10" r="1.7" />
          <circle cx="10" cy="10" r="1.7" />
          <circle cx="16" cy="10" r="1.7" />
        </svg>
        <span className="sr-only">More for {title}</span>
      </button>

      {open && (
        <div
          ref={menu}
          id={menuId}
          role="menu"
          aria-label={title}
          style={{ left: at.x, top: at.y }}
          className="glass fixed z-50 max-h-[calc(100dvh-16px)] w-[260px] overflow-y-auto rounded-2xl p-1.5 shadow-xl"
        >
          <p className="truncate px-3 pt-1.5 pb-1 font-display text-base font-semibold text-ink">{title}</p>
          {status !== "finished" ? (
            <>
              <Link role="menuitem" href={`/books/${bookId}#log`} className={itemClass}>
                Log progress
              </Link>
              <form action={updateShelfAction} onSubmit={() => setTimeout(close, 400)}>
                {hidden}
                <input type="hidden" name="status" value="finished" />
                <PendingButton role="menuitem" type="submit" className={itemClass}>
                  Finished it today
                </PendingButton>
              </form>
            </>
          ) : (
            <Link role="menuitem" href={`/books/${bookId}#log`} className={itemClass}>
              Change finish date…
            </Link>
          )}

          <p className={headingClass}>Move to</p>
          <form action={updateShelfAction} onSubmit={() => setTimeout(close, 400)}>
            {hidden}
            {STATUSES.map(([value, label]) =>
              value === status ? (
                <span key={value} className={cn(itemClass, "pointer-events-none text-ink-muted")}>
                  {label} <span aria-hidden>✓</span>
                </span>
              ) : value === "finished" ? (
                <Link key={value} role="menuitem" href={`/books/${bookId}#log`} className={itemClass}>
                  Read…
                </Link>
              ) : (
                <PendingButton key={value} role="menuitem" type="submit" name="status" value={value} className={itemClass}>
                  {label}
                </PendingButton>
              ),
            )}
          </form>

          <p className={headingClass}>Shelves</p>
          {shelves.length === 0 && <p className="px-3 py-1 text-sm text-ink-muted">No shelves yet. Make one with “New shelf”.</p>}
          {shelves.map((s) => (
            <form key={s.id} action={toggleShelfBookAction}>
              <input type="hidden" name="shelfId" value={s.id} />
              <input type="hidden" name="entryId" value={entryId} />
              <input type="hidden" name="bookId" value={bookId} />
              <input type="hidden" name="on" value={String(!s.on)} />
              <PendingButton role="menuitemcheckbox" aria-checked={s.on} type="submit" className={itemClass}>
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
              <PendingButton role="menuitem" type="submit" className={itemClass}>
                Take out of stack
              </PendingButton>
            </form>
          )}
          <Link role="menuitem" href={`/books/${bookId}/cover`} className={itemClass}>
            Choose cover art
          </Link>
          <button role="menuitem" type="button" onClick={share} className={itemClass}>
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
            <button role="menuitem" type="button" onClick={() => setConfirmRemove(true)} className={cn(itemClass, "text-danger")}>
              Remove from library
            </button>
          )}
        </div>
      )}
    </div>
  );
}
