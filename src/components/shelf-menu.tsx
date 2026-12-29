"use client";

import Link from "next/link";
import { useRef, useState, useTransition } from "react";
import { createPortal } from "react-dom";
import { deleteShelfAction, reorderShelvesAction } from "@/app/(app)/shelf/actions";
import { MakeShelfForm, RenameShelfForm } from "@/components/shelf-forms";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { menuItem } from "@/components/ui/menu";
import { shelfPath } from "@/domain/shelves";
import { Books, Check, PickOne } from "@/components/ui/menu-icons";
import { MoreMenuDivider, MoreMenuItem } from "@/components/ui/more-menu";
import { Popover } from "@/components/ui/popover";
import { themeRoot } from "@/components/ui/theme-root";
import { useDialogFocus } from "@/components/ui/use-dialog-focus";

/**
 * The open shelf's name at the top of a bookcase, a pill that is also the way to the others: every
 * shelf with its count, the way to the open shelf's own page (sharing, replies), and in your
 * own Library making, ordering, renaming and deleting them (each opens a small dialog). On a profile with no shelves it's only a name. Matches the
 * iPhone Library's shelf menu.
 */
export function ShelfMenu({
  all,
  shelves,
  loans = [],
  openId,
  own = false,
}: {
  /** The whole bookcase: "All books" and how many. */
  all: { name: string; count: number; href: string };
  shelves: { id: string; name: string; description: string | null; count: number; href: string }[];
  /** Your Library's own shelves, under yours: Lending and Borrowed, while they hold something. Not yours to rename or order. */
  loans?: { id: string; name: string; count: number; href: string }[];
  /** The shelf showing on its own; null = the whole bookcase. */
  openId: string | null;
  own?: boolean;
}) {
  const [dialog, setDialog] = useState<"new" | "rename" | "reorder" | "delete" | null>(null);
  const root = useRef<HTMLDivElement>(null);
  function close() {
    setDialog(null);
    // The menu row that opened the dialog is gone: focus goes back to the shelf's name.
    requestAnimationFrame(() => root.current?.querySelector("button")?.focus());
  }
  const open = shelves.find((s) => s.id === openId) ?? null;
  const now = open ?? loans.find((s) => s.id === openId) ?? all;
  const name = (
    <>
      <span className="min-w-0 truncate">{now.name}</span>
      <span className="font-normal text-ink-faint">{now.count}</span>
    </>
  );
  if (!own && shelves.length === 0)
    return <p className="flex min-w-0 items-center gap-2 text-lg font-semibold text-ink">{name}</p>;
  const row = (s: { id: string | null; name: string; count: number; href: string }) => {
    const on = s.id === ("id" in now ? now.id : null);
    return (
      <Link key={s.id ?? "all"} role="menuitemradio" aria-checked={on} href={s.href} className={menuItem}>
        <span className="flex min-w-0 items-baseline gap-2">
          <span className="truncate">{s.name}</span>
          <span className="text-ink-faint">{s.count}</span>
        </span>
        {on && <Check />}
      </Link>
    );
  };
  return (
    <div ref={root} className="min-w-0">
      <Popover
        align="left"
        menu
        ariaLabel={`${now.name} ${now.count}, choose a shelf`}
        panelClassName="w-[min(18rem,calc(100vw-1rem))]"
        // A pill like the round buttons beside it, with up and down arrows for "pick one": a bare
        // name with a down arrow read as one more heading that folds (Reading now, Read).
        buttonClassName="tap-target glass flex h-10 max-w-full items-center gap-2 rounded-full border border-line-strong pr-3 pl-3.5 font-semibold text-ink transition-colors hover:border-ink-faint lg:h-9"
        label={
          <>
            <Books />
            {name}
            <PickOne />
          </>
        }
      >
        {[{ ...all, id: null }, ...shelves].map(row)}
        {loans.length > 0 && (
          <>
            <MoreMenuDivider />
            {loans.map(row)}
          </>
        )}
        {open && (
          <>
            <MoreMenuDivider />
            {/* The shelf's own page: who can see it, its link, its order and notes; on a friend's, cheers, replies and a copy. */}
            <Link role="menuitem" href={shelfPath(open.id)} className={menuItem}>
              {own ? "Share this shelf" : "Open this shelf's page"}
            </Link>
          </>
        )}
        {own && (
          <>
            {!open && <MoreMenuDivider />}
            <MoreMenuItem onSelect={() => setDialog("new")}>New shelf</MoreMenuItem>
            {shelves.length > 1 && <MoreMenuItem onSelect={() => setDialog("reorder")}>Reorder shelves</MoreMenuItem>}
            {open && (
              <>
                <MoreMenuItem onSelect={() => setDialog("rename")}>Rename this shelf</MoreMenuItem>
                <MoreMenuItem danger onSelect={() => setDialog("delete")}>
                  Delete this shelf
                </MoreMenuItem>
              </>
            )}
          </>
        )}
      </Popover>
      {dialog === "new" && (
        <ShelfDialog title="New shelf" onClose={close}>
          <MakeShelfForm onSaved={close} onCancel={close} />
        </ShelfDialog>
      )}
      {dialog === "reorder" && (
        <ShelfDialog title="Reorder shelves" onClose={close}>
          <ReorderShelves shelves={shelves} onClose={close} />
        </ShelfDialog>
      )}
      {open && dialog === "rename" && (
        <ShelfDialog title="Rename shelf" onClose={close}>
          <RenameShelfForm shelfId={open.id} name={open.name} description={open.description} onSaved={close} onCancel={close} />
        </ShelfDialog>
      )}
      {open && dialog === "delete" && (
        <ShelfDialog title={`Delete “${open.name}”?`} onClose={close}>
          <p className="text-sm text-ink-muted">Its books stay in your library.</p>
          <form action={deleteShelfAction} className="flex justify-end gap-2">
            <input type="hidden" name="shelfId" value={open.id} />
            <Button type="button" size="sm" variant="ghost" onClick={close} data-autofocus>
              Cancel
            </Button>
            <Button type="submit" size="sm" variant="danger">
              Delete shelf
            </Button>
          </form>
        </ShelfDialog>
      )}
    </div>
  );
}

/** Your shelves in a list, each with a way up and down. */
function ReorderShelves({ shelves, onClose }: { shelves: { id: string; name: string }[]; onClose: () => void }) {
  const [list, setList] = useState(shelves);
  const [failed, setFailed] = useState(false);
  const [pending, start] = useTransition();
  const rows = useRef<HTMLOListElement>(null);

  function move(from: number, to: number) {
    const next = [...list];
    next.splice(to, 0, ...next.splice(from, 1));
    setList(next);
    // Focus follows the shelf, onto the same arrow (or the other one at an end of the list).
    requestAnimationFrame(() => {
      const row = rows.current?.children[to];
      const [up, down] = row ? [...row.querySelectorAll<HTMLButtonElement>("button")] : [];
      (to < from ? (up?.disabled ? down : up) : down?.disabled ? up : down)?.focus();
    });
  }
  function save() {
    setFailed(false);
    start(async () => {
      const fields = new FormData();
      fields.set("shelfIds", JSON.stringify(list.map((s) => s.id)));
      const { ok } = await reorderShelvesAction(fields);
      if (ok) onClose();
      else setFailed(true);
    });
  }

  const arrow =
    "tap-target grid size-9 place-items-center rounded-full text-ink-muted hover:bg-surface-sunken hover:text-ink disabled:opacity-30";
  return (
    <>
      <ol ref={rows} className="flex max-h-[50dvh] flex-col divide-y divide-line overflow-y-auto">
        {list.map((s, i) => (
          <li key={s.id} className="flex items-center justify-between gap-3 py-1.5">
            <span className="min-w-0 truncate text-ink">{s.name}</span>
            <span className="flex shrink-0 gap-3">
              <button
                type="button"
                aria-label={`Move ${s.name} up`}
                disabled={i === 0}
                onClick={() => move(i, i - 1)}
                className={arrow}
              >
                <Arrow d="m5 12.5 5-5 5 5" />
              </button>
              <button
                type="button"
                aria-label={`Move ${s.name} down`}
                disabled={i === list.length - 1}
                onClick={() => move(i, i + 1)}
                className={arrow}
              >
                <Arrow d="m5 7.5 5 5 5-5" />
              </button>
            </span>
          </li>
        ))}
      </ol>
      {failed && <ErrorText>Couldn&apos;t save. Try again.</ErrorText>}
      <div className="flex justify-end gap-2">
        <Button type="button" size="sm" variant="ghost" onClick={onClose}>
          Cancel
        </Button>
        <Button type="button" size="sm" disabled={pending} onClick={save}>
          {pending ? "Saving…" : "Save"}
        </Button>
      </div>
    </>
  );
}

function Arrow({ d }: { d: string }) {
  return (
    <svg
      aria-hidden
      viewBox="0 0 20 20"
      className="size-4"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      <path d={d} />
    </svg>
  );
}

/** A small pop-up about your shelves: a name to type, a question. */
export function ShelfDialog({ title, onClose, children }: { title: string; onClose: () => void; children: React.ReactNode }) {
  const dialog = useRef<HTMLDivElement>(null);
  useDialogFocus(dialog, true);
  // On the app's themed layer (your colors), not inside the shelf's heading: that can sit inside
  // something that clips or blurs.
  return createPortal(
    <div
      ref={dialog}
      role="dialog"
      aria-modal="true"
      aria-labelledby="shelf-dialog-title"
      className="fixed inset-0 z-50 grid animate-fade-in place-items-center bg-bg/70 p-4 backdrop-blur-sm"
      onClick={(e) => e.target === e.currentTarget && onClose()}
      onKeyDown={(e) => e.key === "Escape" && onClose()}
    >
      <div className="glass flex w-full max-w-sm animate-rise-in flex-col gap-4 rounded-2xl border border-line bg-surface-raised p-5 shadow-[var(--shadow-md)]">
        <h2 id="shelf-dialog-title" className="font-display text-xl font-semibold text-ink">
          {title}
        </h2>
        {children}
      </div>
    </div>,
    themeRoot(),
  );
}
