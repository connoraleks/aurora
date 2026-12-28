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
  stackBooksAction,
  toggleShelfBookAction,
} from "@/app/(app)/shelf/actions";
import { dropIntent, sectionDrop, type BookcaseStatus, type DropIntent, type SectionDrop } from "@/domain/bookcase";
import { localToday } from "@/domain/days";
import { cn } from "@/lib/cn";
import { sectionOutline, useKeepsakeDrop } from "./keepsake-dnd";
import { MakeShelfForm } from "./shelf-forms";
import { ShelfDialog } from "./shelf-menu";
import { useDialogFocus } from "./ui/use-dialog-focus";

/**
 * Drag and drop and select mode for your own Library on the website, matching the iPhone
 * app (ios/Aurora/Shelf/BookDrag.swift, BookMenu.swift): drag a cover onto a shelf
 * (they line up along the bottom while you drag) or onto another section (Want to read, Read in 2024, Read, date unknown…) to move it there;
 * in My order, drop a cover on another in the same section (or on a custom shelf)
 * on another to move it there; drop it on the center of a cover with the same status (Read
 * books of any year) to stack them; Select books to act on several.
 */

export interface DragBook {
  entryId: string;
  bookId: string;
  status: string;
  finishedOn?: string | null;
  /** The stack it's in (a lone member shows as a book), if any. */
  stackId?: string | null;
}

interface LibraryState {
  dragging: DragBook | null;
  setDragging: (b: DragBook | null) => void;
  selecting: boolean;
  setSelecting: (on: boolean) => void;
  selected: Set<string>;
  /** Pick these books, or drop them again when all of them are picked: a book, or a whole stack. */
  toggle: (entryIds: string[]) => void;
  toast: (text: string) => void;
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
  stackOf = {},
}: {
  children: React.ReactNode;
  stackGroupOf?: Record<string, string>;
  stackOf?: Record<string, string>;
  shelves: { id: string; name: string }[];
}) {
  const [dragging, setDragging] = useState<DragBook | null>(null);
  const [selecting, setSelectingState] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [message, setMessage] = useState<string | null>(null);
  const [dating, setDating] = useState<{ book: DragBook; suggested: string } | null>(null);
  const [stackTarget, setStackTarget] = useState<string | null>(null);

  useEffect(() => {
    if (!message) return;
    const t = setTimeout(() => setMessage(null), 2500);
    return () => clearTimeout(t);
  }, [message]);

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
      toast: setMessage,
      pickDate: (book, suggested) => setDating({ book, suggested }),
      stackGroupOf,
      stackOf,
      stackTarget,
      setStackTarget,
    }),
    [dragging, selecting, selected, stackGroupOf, stackOf, stackTarget],
  );

  return (
    <Ctx.Provider value={value}>
      {children}
      {dating && <FinishDateDialog {...dating} onClose={() => setDating(null)} toast={setMessage} />}
      {/* On a phone it sits above the tab bar, not on it. */}
      <div className="pointer-events-none fixed inset-x-0 bottom-[calc(max(1rem,env(safe-area-inset-bottom))+4.75rem)] z-40 flex flex-col items-center gap-2 px-3 sm:bottom-4">
        {message && (
          <p
            role="status"
            className="glass pointer-events-auto rounded-full px-4 py-2 text-sm font-medium text-ink shadow-lg"
          >
            {message}
          </p>
        )}
        {selecting && <SelectionBar shelves={shelves} />}
        {dragging && !selecting && shelves.length > 0 && <ShelfTray shelves={shelves} />}
      </div>
    </Ctx.Provider>
  );
}

/** While a book is dragged: your shelves along the bottom of the window, each taking the book. */
function ShelfTray({ shelves }: { shelves: { id: string; name: string }[] }) {
  return (
    <div className="glass pointer-events-auto flex max-w-xl flex-wrap items-center justify-center gap-2 rounded-3xl bg-surface-raised p-2.5 shadow-xl">
      <span className="px-1.5 text-sm text-ink-muted">Add to</span>
      {shelves.map((s) => (
        <ShelfDrop key={s.id} shelf={s} />
      ))}
    </div>
  );
}

function ShelfDrop({ shelf }: { shelf: { id: string; name: string } }) {
  const lib = useLibrary()!;
  const [over, setOver] = useState(false);
  const [, start] = useTransition();
  return (
    <span
      data-shelf-drop={shelf.id}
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
        if (!book) return;
        start(async () => {
          const { error } = await toggleShelfBookAction(form({ shelfId: shelf.id, entryId: book.entryId, bookId: book.bookId, on: "true" }));
          lib.toast(error ?? `Added to ${shelf.name}`);
        });
      }}
    >
      <span className="pointer-events-none truncate">{shelf.name}</span>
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
  const arranging = (entryId: string | undefined) => !!arrange && !!entryId && arrange.ids.includes(entryId);
  const stacking = (entryId: string | undefined) => stackable(lib, entryId, book.entryId);
  const claim = (it: DropIntent | null) =>
    lib.setStackTarget((current) => (it === "stack" ? book.entryId : current === book.entryId ? null : current));
  const intentFor = (e: React.DragEvent<HTMLElement>, entryId: string | undefined): DropIntent | null => {
    const canStack = stacking(entryId);
    if (!arranging(entryId) && !canStack) return null;
    const { x, y } = pointerAt(e);
    const it = dropIntent(x, y, vertical, canStack);
    // Without My order, the edges do nothing; only the center (stack) does.
    return it === "stack" || arranging(entryId) ? it : null;
  };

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
        const next = intentFor(e, id);
        // Handled here when it would land or stack; otherwise the section may take it.
        if (next) e.preventDefault();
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
            const { ok } = await stackBooksAction(
              form({ entryIds: JSON.stringify([book.entryId, moved.entryId]), stackId: book.stackId ?? "" }),
            );
            lib.toast(ok ? "Stacked" : "Couldn't stack those. Try again.");
          });
          return;
        }
        if (!arrange) return;
        const next = arrange.ids.filter((id) => id !== moved.entryId);
        const at = next.indexOf(book.entryId);
        next.splice(it === "after" ? at + 1 : at, 0, moved.entryId);
        if (next.every((id, i) => id === arrange.ids[i])) return;
        start(async () => {
          const { ok } = arrange.shelfId
            ? await reorderShelfBooksAction(form({ shelfId: arrange.shelfId, entryIds: JSON.stringify(next) }))
            : arrange.stackId
              ? await reorderStackAction(form({ stackId: arrange.stackId, entryIds: JSON.stringify(next) }))
              : arrange.readShelf
                ? await reorderReadShelfAction(form({ entryIds: JSON.stringify(next) }))
                : await reorderLibraryAction(form({ entryIds: JSON.stringify(next) }));
          if (!ok) lib.toast("Couldn't save that order. Try again.");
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
          lib.toast(ok ? "Added to the stack" : "Couldn't add it. Try again.");
        });
      }}
    >
      {children}
    </div>
  );
}

/** The choice in "Add to shelf…" that makes one. */
const NEW_SHELF = "new";

/** While picking books (options › View › Select books): what to do with them, and Done. */
function SelectionBar({ shelves }: { shelves: { id: string; name: string }[] }) {
  const lib = useLibrary()!;
  const [pending, start] = useTransition();
  const [confirm, setConfirm] = useState(false);
  const [naming, setNaming] = useState(false);
  const ids = [...lib.selected];
  const count = ids.length;
  const n = `${count} ${count === 1 ? "book" : "books"}`;

  function run(action: (fd: FormData) => Promise<{ ok: boolean }>, fields: Record<string, string>, done: string) {
    start(async () => {
      const { ok } = await action(form({ entryIds: JSON.stringify(ids), ...fields }));
      lib.toast(ok ? done : "Something went wrong. Try again.");
      if (ok) lib.setSelecting(false);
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
          if (status) run(moveBooksAction, { status }, `Moved ${n} to ${label}`);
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
            lib.toast("Stacks hold books with one status, like all Read.");
            return;
          }
          // A stack among them takes the others in.
          const stacks = new Set(ids.map((id) => lib.stackOf[id]));
          const into = [...stacks].find(Boolean);
          if (into && stacks.size === 1) {
            lib.toast("Those are one stack already.");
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
          const { ok } = await moveBooksAction(form({ entryIds: JSON.stringify([book.entryId]), status }));
          lib.toast(ok ? `Moved to ${action.kind === "status" ? SECTION_LABEL[status] : title}` : "Couldn't move that book. Try again.");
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
  toast,
}: {
  book: DragBook;
  suggested: string;
  onClose: () => void;
  toast: (text: string) => void;
}) {
  const [day, setDay] = useState(suggested);
  const [pending, start] = useTransition();
  const save = (finishedOn: string) =>
    start(async () => {
      const { ok } = await moveBooksAction(
        form({ entryIds: JSON.stringify([book.entryId]), status: "finished", finishedOn }),
      );
      toast(ok ? (finishedOn ? `Moved to Read in ${finishedOn.slice(0, 4)}` : "Moved to Read, date unknown") : "Couldn't save. Try again.");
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
