"use client";

import { useRef, useState, useTransition } from "react";
import { createPortal } from "react-dom";
import { deleteShelfAction, reorderShelvesAction } from "@/app/(app)/shelf/actions";
import { RenameShelfForm } from "@/components/shelf-forms";
import { Button } from "@/components/ui/button";
import { MoreMenu, MoreMenuDivider, MoreMenuItem } from "@/components/ui/more-menu";
import { useDialogFocus } from "@/components/ui/use-dialog-focus";

/**
 * The three-dot menu beside one of your own shelves' names: rename it, put your shelves in
 * order, delete it. Each opens a small dialog. Matches the iPhone Library's shelf menu.
 */
export function ShelfMenu({
  shelf,
  shelves,
}: {
  shelf: { id: string; name: string; description: string | null };
  shelves: { id: string; name: string }[];
}) {
  const [open, setOpen] = useState<"rename" | "reorder" | "delete" | null>(null);
  const root = useRef<HTMLSpanElement>(null);
  function close() {
    setOpen(null);
    // The menu row that opened the dialog is gone: focus goes back to the three dots.
    requestAnimationFrame(() => root.current?.querySelector("button")?.focus());
  }
  return (
    <span ref={root} className="inline-flex">
      <MoreMenu label={`More for ${shelf.name}`}>
        <MoreMenuItem onSelect={() => setOpen("rename")}>Rename shelf</MoreMenuItem>
        {shelves.length > 1 && <MoreMenuItem onSelect={() => setOpen("reorder")}>Reorder shelves</MoreMenuItem>}
        <MoreMenuDivider />
        <MoreMenuItem danger onSelect={() => setOpen("delete")}>
          Delete shelf
        </MoreMenuItem>
      </MoreMenu>
      {open === "rename" && (
        <Dialog title="Rename shelf" onClose={close}>
          <RenameShelfForm
            shelfId={shelf.id}
            name={shelf.name}
            description={shelf.description}
            onSaved={close}
            onCancel={close}
          />
        </Dialog>
      )}
      {open === "reorder" && (
        <Dialog title="Reorder shelves" onClose={close}>
          <ReorderShelves shelves={shelves} onClose={close} />
        </Dialog>
      )}
      {open === "delete" && (
        <Dialog title={`Delete “${shelf.name}”?`} onClose={close}>
          <p className="text-sm text-ink-muted">Its books stay in your library.</p>
          <form action={deleteShelfAction} className="flex justify-end gap-2">
            <input type="hidden" name="shelfId" value={shelf.id} />
            <Button type="button" size="sm" variant="ghost" onClick={close} data-autofocus>
              Cancel
            </Button>
            <Button type="submit" size="sm" variant="danger">
              Delete shelf
            </Button>
          </form>
        </Dialog>
      )}
    </span>
  );
}

/** Your shelves in a list, each with a way up and down (dragging the shelf pills works too, with a mouse). */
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
      {failed && (
        <p role="alert" className="text-sm text-danger">
          Couldn&apos;t save. Try again.
        </p>
      )}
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

function Dialog({ title, onClose, children }: { title: string; onClose: () => void; children: React.ReactNode }) {
  const dialog = useRef<HTMLDivElement>(null);
  useDialogFocus(dialog, true);
  // On the page's own layer: the shelf's heading can sit inside something that clips or blurs.
  return createPortal(
    <div
      ref={dialog}
      role="dialog"
      aria-modal="true"
      aria-labelledby="shelf-dialog-title"
      className="fixed inset-0 z-50 grid place-items-center bg-black/50 p-4"
      onClick={(e) => e.target === e.currentTarget && onClose()}
      onKeyDown={(e) => e.key === "Escape" && onClose()}
    >
      <div className="glass flex w-full max-w-sm flex-col gap-4 rounded-2xl border border-line bg-surface-raised p-5">
        <h2 id="shelf-dialog-title" className="font-display text-xl font-semibold text-ink">
          {title}
        </h2>
        {children}
      </div>
    </div>,
    document.body,
  );
}
