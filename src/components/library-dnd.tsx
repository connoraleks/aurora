"use client";

import { createContext, useContext, useEffect, useMemo, useRef, useState, useTransition } from "react";
import {
  addBooksToShelfAction,
  moveBooksAction,
  removeBooksAction,
  reorderLibraryAction,
  reorderReadShelfAction,
  reorderShelfBooksAction,
  reorderStackAction,
  restackAction,
  setFormatAction,
  stackBooksAction,
  toggleShelfBookAction,
  undoMovesAction,
  unstackBooksAction,
} from "@/app/(app)/shelf/actions";
import { dropIntent, sectionDrop, type BookcaseStatus, type DropIntent, type SectionDrop } from "@/domain/bookcase";
import { localToday } from "@/domain/days";
import { FORMATS, LABELS } from "@/domain/settings";
import { MOVE_AT_ONCE, type MovedBook } from "@/domain/shelve";
import { cn } from "@/lib/cn";
import { sectionOutline, useKeepsakeDrop } from "./keepsake-dnd";
import { useOrderChoice, type OrderChoice } from "./my-order";
import { MakeShelfForm } from "./shelf-forms";
import { ShelfDialog } from "./shelf-menu";
import { FootBar, showNote, type Note } from "./ui/note";
import { useDialogFocus } from "./ui/use-dialog-focus";

/**
 * Drag and drop and select mode for your own Library on the website, matching the iPhone
 * app (ios/Aurora/Shelf/BookDrag.swift, BookMenu.swift): drag a cover onto a shelf
 * (they line up along the bottom while you drag) or onto another section (Want to read, Read in 2024, Read, date unknown…) to move it there;
 * in My order, drop a cover on another in the same section (or on a custom shelf)
 * to move it there (in any other order it goes back, and a note offers My order); drop it on the center of a cover with the same status (Read
 * books of any year) to stack them; on an open stack, drop a cover along the bottom to take
 * it out; Select books to act on several.
 */

export interface DragBook {
  entryId: string;
  bookId: string;
  status: string;
  finishedOn?: string | null;
  /** The stack it's in (a lone member shows as a book), if any. */
  stackId?: string | null;
}

/** The stack that's open, whole and in order, so a book can be taken out of it and put back. */
export interface OpenStack {
  id: string;
  name: string;
  ids: string[];
  /** You arranged it yourself. */
  ordered: boolean;
}

interface LibraryState {
  dragging: DragBook | null;
  setDragging: (b: DragBook | null) => void;
  selecting: boolean;
  setSelecting: (on: boolean) => void;
  selected: Set<string>;
  /** Pick these books, or drop them again when all of them are picked: a book, or a whole stack. */
  toggle: (entryIds: string[]) => void;
  /** Puts the bookcase in another order. */
  order: ReturnType<typeof useOrderChoice>;
  /** Ask for the day a dropped book was read. */
  pickDate: (book: DragBook, suggested: string) => void;
  /** What each book shown can stack with (entry id -> its status): books that share it. */
  stackGroupOf: Record<string, string>;
  /** The stack each stacked book is in (entry id -> stack id). */
  stackOf: Record<string, string>;
  /**
   * The tile a hovering book would stack onto, if any. While set, the section around it
   * doesn't offer to take the book (a book from another year stacks instead of moving).
   */
  stackTarget: string | null;
  setStackTarget: (update: (current: string | null) => string | null) => void;
}

const Ctx = createContext<LibraryState | null>(null);
export const useLibrary = () => useContext(Ctx);

const MIME = "application/x-aurora-book";
const STATUSES = [
  ["reading", "Reading now"],
  ["want_to_read", "Want to read"],
  ["finished", "Read"],
  ["did_not_finish", "Didn't finish"],
] as const;

function form(fields: Record<string, string>) {
  const fd = new FormData();
  for (const [k, v] of Object.entries(fields)) fd.set(k, v);
  return fd;
}

export function readDrag(event: React.DragEvent): DragBook | null {
  try {
    const raw = event.dataTransfer.getData(MIME);
    return raw ? (JSON.parse(raw) as DragBook) : null;
  } catch {
    return null;
  }
}

export function LibraryProvider({
  children,
  shelves,
  stackGroupOf = {},
  openStack = null,
  stackOf = {},
}: {
  children: React.ReactNode;
  stackGroupOf?: Record<string, string>;
  stackOf?: Record<string, string>;
  shelves: { id: string; name: string }[];
  openStack?: OpenStack | null;
}) {
  const [dragging, setDragging] = useState<DragBook | null>(null);
  const [selecting, setSelectingState] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const order = useOrderChoice();
  const [dating, setDating] = useState<{ book: DragBook; suggested: string } | null>(null);
  const [stackTarget, setStackTarget] = useState<string | null>(null);

  // A drag cancelled outside the window never reaches a target; drop the tray anyway.
  useEffect(() => {
    if (!dragging) return;
    const end = () => {
      setDragging(null);
      setStackTarget(null);
    };
    window.addEventListener("dragend", end);
    window.addEventListener("drop", end);
    return () => {
      window.removeEventListener("dragend", end);
      window.removeEventListener("drop", end);
    };
  }, [dragging]);

  const value = useMemo<LibraryState>(
    () => ({
      dragging,
      setDragging,
      selecting,
      setSelecting: (on) => {
        setSelectingState(on);
        setSelected(new Set());
      },
      selected,
      toggle: (ids) =>
        setSelected((s) => {
          const next = new Set(s);
          const drop = ids.every((id) => s.has(id));
          for (const id of ids) if (drop) next.delete(id); else next.add(id);
          return next;
        }),
      order,
      pickDate: (book, suggested) => setDating({ book, suggested }),
      stackGroupOf,
      stackOf,
      stackTarget,
      setStackTarget,
    }),
    [dragging, selecting, selected, order, stackGroupOf, stackOf, stackTarget],
  );

  return (
    <Ctx.Provider value={value}>
      {children}
      {dating && <FinishDateDialog {...dating} onClose={() => setDating(null)} />}
      <FootBar>
        {selecting && <SelectionBar shelves={shelves} />}
        {dragging && !selecting && (shelves.length > 0 || openStack) && <ShelfTray shelves={shelves} openStack={openStack} />}
      </FootBar>
    </Ctx.Provider>
  );
}

/**
 * While a book is dragged: your shelves along the bottom of the window, each taking the book.
 * On an open stack, the way out of it comes first.
 */
function ShelfTray({ shelves, openStack }: { shelves: { id: string; name: string }[]; openStack: OpenStack | null }) {
  return (
    <div className="glass pointer-events-auto flex max-w-xl flex-wrap items-center justify-center gap-2 rounded-3xl bg-surface-raised p-2.5 shadow-xl">
      {openStack && (
        <TrayDrop name="Take out of the stack" id="out" onBook={(book) => takeOut(book, openStack)} />
      )}
      {shelves.length > 0 && <span className="px-1.5 text-sm text-ink-muted">Add to</span>}
      {shelves.map((s) => (
        <TrayDrop
          key={s.id}
          id={s.id}
          name={s.name}
          onBook={async (book) => {
            const { error } = await toggleShelfBookAction(form({ shelfId: s.id, entryId: book.entryId, bookId: book.bookId, on: "true" }));
            showNote(error ? { text: error, problem: true } : { text: `Added to ${s.name}` });
          }}
        />
      ))}
    </div>
  );
}

/** Takes a book out of the open stack; Undo puts it back where it stood. */
async function takeOut(book: DragBook, stack: OpenStack) {
  const { ok } = await unstackBooksAction(form({ entryIds: JSON.stringify([book.entryId]) }));
  if (!ok) return showNote({ text: "Couldn't take it out. Try again.", problem: true });
  showNote({
    text: "Taken out of the stack",
    act: {
      label: "Undo",
      run: async () => {
        const back = await restackAction(
          form({ entryIds: JSON.stringify(stack.ids), stackId: stack.id, name: stack.name, ordered: String(stack.ordered) }),
        );
        if (!back.ok) showNote({ text: "Couldn't put it back. Try again.", problem: true });
      },
    },
  });
}

/** One place in the tray that takes the dragged book. */
function TrayDrop({ id, name, onBook }: { id: string; name: string; onBook: (book: DragBook) => Promise<void> }) {
  const lib = useLibrary()!;
  const [over, setOver] = useState(false);
  const [, start] = useTransition();
  return (
    <span
      data-shelf-drop={id}
      className={cn(
        "inline-flex h-10 max-w-52 items-center rounded-full border px-3.5 text-sm font-medium transition",
        over ? "scale-105 border-transparent bg-primary text-primary-ink" : "border-line-strong text-ink",
      )}
      onDragOver={(e) => {
        if (!e.dataTransfer.types.includes(MIME)) return;
        e.preventDefault();
        setOver(true);
      }}
      onDragLeave={() => setOver(false)}
      onDrop={(e) => {
        e.preventDefault();
        const book = readDrag(e);
        lib.setDragging(null);
        if (book) start(() => onBook(book));
      }}
    >
      <span className="pointer-events-none truncate">{name}</span>
    </span>
  );
}

/** The books a tile can be rearranged among: its Library section, a custom shelf, or a stack. */
export interface Arrange {
  ids: string[];
  /** The custom shelf being arranged; null = your Library section (or a stack). */
  shelfId: string | null;
  /** The open stack being arranged. */
  stackId?: string | null;
  /** The one Read shelf of "Group by Status": its order is saved apart from the year shelves'. */
  readShelf?: boolean;
  /**
   * The books are in another order, so one dropped here goes back: why, and what would let it
   * stay. `ids` are then in My order, not as they show.
   */
  off?: { why: string; button: string; order: OrderChoice; places: boolean };
}

const UNSAVED_ORDER: Note = { text: "Couldn't save that order. Try again.", problem: true };

/** Saves the books' new order, wherever they are arranged. */
function saveOrder(arrange: Arrange, ids: string[]): Promise<{ ok: boolean }> {
  const entryIds = JSON.stringify(ids);
  if (arrange.shelfId) return reorderShelfBooksAction(form({ shelfId: arrange.shelfId, entryIds }));
  if (arrange.stackId) return reorderStackAction(form({ stackId: arrange.stackId, entryIds }));
  return arrange.readShelf ? reorderReadShelfAction(form({ entryIds })) : reorderLibraryAction(form({ entryIds }));
}

/** Whether two books can be stacked: they share a status (Read books can be from different years). */
function stackable(lib: LibraryState, a: string | undefined, b: string): boolean {
  return !!a && a !== b && lib.stackGroupOf[a] != null && lib.stackGroupOf[a] === lib.stackGroupOf[b];
}

/** Where the pointer sits over a tile, as fractions of its size. */
function pointerAt(e: React.DragEvent<HTMLElement>): { x: number; y: number } {
  const r = e.currentTarget.getBoundingClientRect();
  return { x: r.width ? (e.clientX - r.left) / r.width : 0.5, y: r.height ? (e.clientY - r.top) / r.height : 0.5 };
}

/**
 * Wraps one book tile: makes it draggable, a reorder target (My order), a stack target
 * (drop on the direct center of the cover), and selectable. While a book hovers, a bar shows
 * the side it will land on, or an outline shows it will stack.
 */
export function LibraryBook({
  book,
  arrange,
  vertical = false,
  children,
}: {
  book: DragBook;
  arrange?: Arrange | null;
  /** A list row (top/bottom halves) rather than a cover (left/right). */
  vertical?: boolean;
  children: React.ReactNode;
}) {
  const lib = useLibrary();
  const [intent, setIntent] = useState<DropIntent | null>(null);
  const [, start] = useTransition();
  if (!lib) return <>{children}</>;
  const on = lib.selected.has(book.entryId);
  // A book from the same section (or shelf) is rearranged here, and one with the same status
  // stacks when dropped on the center. Anything else passes through to this section, which
  // moves it: so does a Read book from another year dropped on an edge.
  const arranging = (entryId: string | undefined) => !!arrange && !!entryId && (arrange.ids.includes(entryId) || arrange.off?.places === false);
  const stacking = (entryId: string | undefined) => stackable(lib, entryId, book.entryId);
  const claim = (it: DropIntent | null) =>
    lib.setStackTarget((current) => (it === "stack" ? book.entryId : current === book.entryId ? null : current));
  const intentFor = (e: React.DragEvent<HTMLElement>, entryId: string | undefined): DropIntent | null => {
    const canStack = stacking(entryId);
    if (!arranging(entryId) && !canStack) return null;
    const { x, y } = pointerAt(e);
    const it = dropIntent(x, y, vertical, canStack);
    // A book from another section only stacks; its edges are the section's.
    return it === "stack" || arranging(entryId) ? it : null;
  };
  // Not in My order: nothing shows where the book would land, because it goes back.
  const shown = (it: DropIntent | null) => (it !== "stack" && arrange?.off ? null : it);

  return (
    <div
      className={cn(
        "relative transition",
        intent === "stack" && "scale-105 rounded-xl ring-4 ring-accent/60",
        lib.selecting && !on && "opacity-60",
      )}
      onDragStart={(e) => {
        if (lib.selecting) return e.preventDefault();
        e.dataTransfer.setData(MIME, JSON.stringify(book));
        e.dataTransfer.effectAllowed = "move";
        lib.setDragging(book);
      }}
      onDragEnd={() => lib.setDragging(null)}
      onDragOver={(e) => {
        const id = lib.dragging?.entryId;
        if (!e.dataTransfer.types.includes(MIME) || id === book.entryId) return;
        if (!arranging(id) && !stacking(id)) return;
        const over = intentFor(e, id);
        // Handled here when it would land, stack or go back; otherwise the section may take it.
        if (over) e.preventDefault();
        const next = shown(over);
        if (next !== intent) {
          setIntent(next);
          claim(next);
        }
      }}
      onDragLeave={(e) => {
        if (e.currentTarget.contains(e.relatedTarget as Node | null)) return;
        setIntent(null);
        claim(null);
      }}
      onDrop={(e) => {
        setIntent(null);
        claim(null);
        const moved = readDrag(e);
        if (!moved || moved.entryId === book.entryId) return;
        const it = intentFor(e, moved.entryId);
        if (!it) return;
        e.preventDefault();
        lib.setDragging(null);
        if (it === "stack") {
          start(async () => {
            const { ok, made } = await stackBooksAction(
              form({ entryIds: JSON.stringify([book.entryId, moved.entryId]), stackId: book.stackId ?? "" }),
            );
            showNote(
              ok
                ? { text: "Stacked", act: undoStack(made ? [book.entryId, moved.entryId] : [moved.entryId]) }
                : { text: "Couldn't stack those. Try again.", problem: true },
            );
          });
          return;
        }
        if (!arrange) return;
        const next = arrange.ids.filter((id) => id !== moved.entryId);
        const at = next.indexOf(book.entryId);
        next.splice(it === "after" ? at + 1 : at, 0, moved.entryId);
        if (arrange.off) {
          const { why, button, order, places } = arrange.off;
          showNote({
            text: `${why}, so it went back.`,
            act: {
              label: button,
              run: async () => {
                // Before the save, so the page it sends back is already in that order.
                lib.order.remember(order);
                if (places) {
                  const { ok } = await saveOrder(arrange, next);
                  showNote(ok ? { text: "Now in My order" } : UNSAVED_ORDER);
                }
                lib.order.show(order);
              },
            },
          });
          return;
        }
        if (next.every((id, i) => id === arrange.ids[i])) return;
        start(async () => {
          const { ok } = await saveOrder(arrange, next);
          if (!ok) showNote(UNSAVED_ORDER);
        });
      }}
      onClickCapture={(e) => {
        if (!lib.selecting) return;
        e.preventDefault();
        e.stopPropagation();
        lib.toggle([book.entryId]);
      }}
    >
      {(intent === "before" || intent === "after") && (
        <span
          aria-hidden
          className={cn(
            "pointer-events-none absolute z-20 rounded-full bg-accent",
            vertical
              ? cn("left-1 right-1 h-1", intent === "before" ? "-top-1.5" : "-bottom-1.5")
              : cn("top-1 bottom-1 w-1", intent === "before" ? "-left-2" : "-right-2"),
          )}
        />
      )}
      {children}
      {lib.selecting && <PickMark on={on} />}
    </div>
  );
}

/** While picking books: whether this one is picked. */
function PickMark({ on }: { on: boolean }) {
  return (
    <span
      className={cn(
        "pointer-events-none absolute right-1.5 top-1.5 z-20 grid size-6 place-items-center rounded-full border-2 text-xs font-bold",
        on ? "border-transparent bg-primary text-primary-ink" : "border-white/85 bg-black/35",
      )}
    >
      {on && (
        <>
          <span aria-hidden>✓</span>
          <span className="sr-only">Picked</span>
        </>
      )}
    </span>
  );
}

/** A stack tile of your Library: while picking books, a tap picks every book in it. */
export function PickStack({ entryIds, children }: { entryIds: string[]; children: React.ReactNode }) {
  const lib = useLibrary();
  if (!lib) return <>{children}</>;
  return (
    <div
      className="relative"
      onClickCapture={(e) => {
        if (!lib.selecting) return;
        e.preventDefault();
        e.stopPropagation();
        lib.toggle(entryIds);
      }}
    >
      {children}
      {lib.selecting && <PickMark on={entryIds.every((id) => lib.selected.has(id))} />}
    </div>
  );
}

/** Undo for a drop that stacked: the books it put in the stack come out again. */
function undoStack(entryIds: string[]): Note["act"] {
  return {
    label: "Undo",
    run: async () => {
      const { ok } = await unstackBooksAction(form({ entryIds: JSON.stringify(entryIds) }));
      if (!ok) showNote({ text: "Couldn't undo that. Try again.", problem: true });
    },
  };
}

/** A stack tile in your Library: drop a cover with the same status on it to add it. */
export function StackDropTarget({
  stackId,
  memberId,
  children,
}: {
  stackId: string;
  /** Any book in the stack, to tell its status. */
  memberId: string;
  children: React.ReactNode;
}) {
  const lib = useLibrary();
  const [over, setOver] = useState(false);
  const [, start] = useTransition();
  if (!lib) return <>{children}</>;
  return (
    <div
      className={cn("relative transition", over && "scale-105 rounded-xl ring-4 ring-accent/60")}
      onDragOver={(e) => {
        if (!e.dataTransfer.types.includes(MIME) || !stackable(lib, lib.dragging?.entryId, memberId)) return;
        e.preventDefault();
        if (!over) {
          setOver(true);
          lib.setStackTarget(() => stackId);
        }
      }}
      onDragLeave={(e) => {
        if (e.currentTarget.contains(e.relatedTarget as Node | null)) return;
        setOver(false);
        lib.setStackTarget((current) => (current === stackId ? null : current));
      }}
      onDrop={(e) => {
        setOver(false);
        lib.setStackTarget((current) => (current === stackId ? null : current));
        const moved = readDrag(e);
        if (!moved || !stackable(lib, moved.entryId, memberId)) return;
        e.preventDefault();
        lib.setDragging(null);
        if (moved.stackId === stackId) return;
        start(async () => {
          const { ok } = await stackBooksAction(form({ entryIds: JSON.stringify([moved.entryId]), stackId }));
          showNote(ok ? { text: "Added to the stack", act: undoStack([moved.entryId]) } : { text: "Couldn't add it. Try again.", problem: true });
        });
      }}
    >
      {children}
    </div>
  );
}

/** Undo for books moved to another status: each goes back where it stood, last moved first. */
function undoMoves(moves: MovedBook[]): Note["act"] {
  return {
    label: "Undo",
    run: async () => {
      let ok = true;
      for (let end = moves.length; ok && end > 0; end -= MOVE_AT_ONCE) ({ ok } = await undoMovesAction(moves.slice(Math.max(0, end - MOVE_AT_ONCE), end)));
      if (!ok) showNote({ text: "Couldn't undo that. Try again.", problem: true });
    },
  };
}

/** Undo for a format set on several books: each goes back to the one it had. */
function undoFormat(was: Record<string, string[]>): Note["act"] {
  return {
    label: "Undo",
    run: async () => {
      const done = await Promise.all(Object.entries(was).map(([format, ids]) => setFormatAction(form({ entryIds: JSON.stringify(ids), format }))));
      if (done.some(({ ok }) => !ok)) showNote({ text: "Couldn't undo that. Try again.", problem: true });
    },
  };
}

/** The choice in "Add to shelf…" that makes one. */
const NEW_SHELF = "new";
/** The choice in "Format…" that leaves it open. */
const NO_FORMAT = "none";

/** While picking books (options › View › Select books): what to do with them, and Done. */
function SelectionBar({ shelves }: { shelves: { id: string; name: string }[] }) {
  const lib = useLibrary()!;
  const [pending, start] = useTransition();
  const [confirm, setConfirm] = useState(false);
  const [naming, setNaming] = useState(false);
  const ids = [...lib.selected];
  const count = ids.length;
  const n = `${count} ${count === 1 ? "book" : "books"}`;

  /** `undo`: what the action answered with, turned into the note's Undo. */
  function run<T extends { ok: boolean }>(action: (fd: FormData) => Promise<T>, fields: Record<string, string>, done: string, undo?: (saved: T) => Note["act"]) {
    start(async () => {
      const saved = await action(form({ entryIds: JSON.stringify(ids), ...fields }));
      showNote(saved.ok ? { text: done, act: undo?.(saved) } : { text: "Something went wrong. Try again.", problem: true });
      if (saved.ok) lib.setSelecting(false);
    });
  }

  const addTo = (shelf: { id: string; name: string }) => run(addBooksToShelfAction, { shelfId: shelf.id }, `Added ${n} to ${shelf.name}`);

  const select = "glass h-10 rounded-full border border-line px-3 text-sm text-ink disabled:opacity-(--faded)";
  return (
    <div className="glass pointer-events-auto bg-surface-raised flex w-full max-w-xl flex-wrap items-center gap-2 rounded-3xl p-2.5 shadow-xl">
      <span className="px-2 text-sm font-medium text-ink">{count ? `${n} selected` : "Pick books"}</span>
      <select
        aria-label="Move to"
        className={select}
        disabled={!count || pending}
        value=""
        onChange={(e) => {
          const status = e.target.value;
          const label = STATUSES.find(([s]) => s === status)?.[1] ?? status;
          if (status) run(moveBooksAction, { status }, `Moved ${n} to ${label}`, ({ moves }) => undoMoves(moves));
        }}
      >
        <option value="">Move to…</option>
        <option value="reading">Reading now</option>
        <option value="want_to_read">Want to read</option>
        <option value="finished">Read, date unknown</option>
        <option value="did_not_finish">Didn&apos;t finish</option>
      </select>
      <select
        aria-label="Add to shelf"
        className={select}
        disabled={!count || pending}
        value=""
        onChange={(e) => {
          if (e.target.value === NEW_SHELF) return setNaming(true);
          const shelf = shelves.find((s) => s.id === e.target.value);
          if (shelf) addTo(shelf);
        }}
      >
        <option value="">Add to shelf…</option>
        {shelves.map((s) => (
          <option key={s.id} value={s.id}>
            {s.name}
          </option>
        ))}
        <option value={NEW_SHELF}>New shelf…</option>
      </select>
      <select
        aria-label="Format"
        className={select}
        disabled={!count || pending}
        value=""
        onChange={(e) => {
          const picked = FORMATS.find((f) => f === e.target.value);
          start(async () => {
            const { ok, was } = await setFormatAction(form({ entryIds: JSON.stringify(ids), format: picked ?? "" }));
            showNote(
              ok
                ? { text: picked ? `Set ${n} to ${LABELS.format[picked]}` : `Took the format off ${n}`, act: undoFormat(was) }
                : { text: "Something went wrong. Try again.", problem: true },
            );
            if (ok) lib.setSelecting(false);
          });
        }}
      >
        <option value="">Format…</option>
        {FORMATS.map((f) => (
          <option key={f} value={f}>
            {LABELS.format[f]}
          </option>
        ))}
        <option value={NO_FORMAT}>Not set</option>
      </select>
      {naming && (
        <ShelfDialog title="New shelf" onClose={() => setNaming(false)}>
          <MakeShelfForm
            onSaved={({ shelf }) => {
              setNaming(false);
              if (shelf) addTo(shelf);
            }}
            onCancel={() => setNaming(false)}
          />
        </ShelfDialog>
      )}
      <button
        type="button"
        disabled={count < 2 || pending}
        onClick={() => {
          const groups = new Set(ids.map((id) => lib.stackGroupOf[id]));
          if (groups.size !== 1 || groups.has(undefined as never)) {
            showNote({ text: "Stacks hold books with one status, like all Read.", problem: true });
            return;
          }
          // A stack among them takes the others in.
          const stacks = new Set(ids.map((id) => lib.stackOf[id]));
          const into = [...stacks].find(Boolean);
          if (into && stacks.size === 1) {
            showNote({ text: "Those are one stack already.", problem: true });
            return;
          }
          run(stackBooksAction, into ? { stackId: into } : {}, into ? "Added to the stack" : `Stacked ${n}`);
        }}
        className="h-10 rounded-full px-3 text-sm font-medium text-ink disabled:opacity-(--faded)"
      >
        Stack
      </button>
      {confirm ? (
        <button
          type="button"
          disabled={!count || pending}
          onClick={() => run(removeBooksAction, {}, `Removed ${n}`)}
          className="h-10 rounded-full bg-danger px-4 text-sm font-medium text-bg disabled:opacity-(--faded)"
        >
          Remove {n}?
        </button>
      ) : (
        <button
          type="button"
          disabled={!count || pending}
          onClick={() => setConfirm(true)}
          className="h-10 rounded-full px-3 text-sm font-medium text-danger disabled:opacity-(--faded)"
        >
          Remove
        </button>
      )}
      <button type="button" onClick={() => lib.setSelecting(false)} className="ml-auto h-10 rounded-full bg-primary px-4 text-sm font-semibold text-primary-ink">
        Done
      </button>
    </div>
  );
}

const SECTION_LABEL: Record<string, string> = {
  reading: "Reading now",
  want_to_read: "Want to read",
  did_not_finish: "Didn't finish",
};

/**
 * A section of the Library (Reading now, Read in 2024, Read, date unknown…) that takes a
 * dragged book and moves it there, as on the iPhone. A year asks which day.
 */
export function SectionDropTarget({
  sectionKey,
  title,
  children,
  className,
  ...rest
}: { sectionKey: string; title: string } & React.HTMLAttributes<HTMLElement>) {
  const lib = useLibrary();
  // Keepsakes land here too, between the books (keepsake-dnd.tsx).
  const keepsakes = useKeepsakeDrop(sectionKey, title);
  const [over, setOver] = useState(false);
  const [, start] = useTransition();
  const drop = (book: DragBook | null): SectionDrop | null =>
    book ? sectionDrop(sectionKey, { status: book.status as BookcaseStatus, finished_on: book.finishedOn ?? null }, localToday()) : null;

  return (
    <section
      {...rest}
      // Not while the book would stack onto a tile inside: it stacks there instead of moving here.
      className={cn(className, "relative rounded-2xl transition", ((over && !lib?.stackTarget) || keepsakes.toEnd) && sectionOutline)}
      onDragOver={(e) => {
        if (keepsakes.over(e)) return;
        if (!lib || lib.selecting || !e.dataTransfer.types.includes(MIME)) return;
        // Reordering a custom shelf happens on the covers themselves.
        if (lib.dragging && !drop(lib.dragging)) return;
        e.preventDefault();
        setOver(true);
      }}
      onDragLeave={(e) => {
        keepsakes.leave(e);
        if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setOver(false);
      }}
      onDrop={(e) => {
        if (keepsakes.drop(e)) return;
        setOver(false);
        if (!lib || e.defaultPrevented) return;
        const book = readDrag(e);
        const action = drop(book);
        if (!book || !action) return;
        e.preventDefault();
        lib.setDragging(null);
        if (action.kind === "pick_date") return lib.pickDate(book, action.suggested);
        const status = action.kind === "status" ? action.status : "finished";
        start(async () => {
          const { ok, moves } = await moveBooksAction(form({ entryIds: JSON.stringify([book.entryId]), status }));
          showNote(
            ok
              ? { text: `Moved to ${action.kind === "status" ? SECTION_LABEL[status] : title}`, act: undoMoves(moves) }
              : { text: "Couldn't move that book. Try again.", problem: true },
          );
        });
      }}
    >
      {children}
      {keepsakes.bar}
    </section>
  );
}

function FinishDateDialog({
  book,
  suggested,
  onClose,
}: {
  book: DragBook;
  suggested: string;
  onClose: () => void;
}) {
  const [day, setDay] = useState(suggested);
  const [pending, start] = useTransition();
  const save = (finishedOn: string) =>
    start(async () => {
      const { ok, moves } = await moveBooksAction(
        form({ entryIds: JSON.stringify([book.entryId]), status: "finished", finishedOn }),
      );
      showNote(
        ok
          ? { text: finishedOn ? `Moved to Read in ${finishedOn.slice(0, 4)}` : "Moved to Read, date unknown", act: undoMoves(moves) }
          : { text: "Couldn't save. Try again.", problem: true },
      );
      onClose();
    });
  const dialog = useRef<HTMLDivElement>(null);
  useDialogFocus(dialog, true);

  return (
    <div
      ref={dialog}
      role="dialog"
      aria-modal="true"
      aria-labelledby="finish-date-title"
      className="fixed inset-0 z-50 grid animate-fade-in place-items-center bg-bg/70 p-4 backdrop-blur-sm"
      onClick={(e) => e.target === e.currentTarget && onClose()}
      onKeyDown={(e) => e.key === "Escape" && onClose()}
    >
      <form
        className="glass flex w-full max-w-sm animate-rise-in flex-col gap-4 rounded-2xl border border-line p-5 shadow-[var(--shadow-md)]"
        onSubmit={(e) => {
          e.preventDefault();
          if (day) save(day);
        }}
      >
        <h2 id="finish-date-title" className="font-display text-xl font-semibold">
          When did you finish it?
        </h2>
        <input
          type="date"
          value={day}
          max={localToday()}
          onChange={(e) => setDay(e.target.value)}
          data-autofocus
          className="h-11 rounded-xl border border-line bg-transparent px-3 text-base text-ink"
        />
        <div className="flex flex-wrap items-center justify-between gap-2">
          <button type="button" className="text-sm text-ink-muted hover:text-ink" disabled={pending} onClick={() => save("")}>
            I don&apos;t remember
          </button>
          <div className="flex gap-2">
            <button type="button" className="h-10 rounded-full px-4 text-sm text-ink-muted hover:text-ink" onClick={onClose}>
              Cancel
            </button>
            <button
              type="submit"
              disabled={pending || !day}
              className="h-10 rounded-full bg-primary px-4 text-sm font-semibold text-primary-ink disabled:opacity-(--faded)"
            >
              Save
            </button>
          </div>
        </div>
      </form>
    </div>
  );
}
