"use client";

import { createContext, useContext, useEffect, useMemo, useState, useTransition } from "react";
import {
  addBooksToShelfAction,
  moveBooksAction,
  removeBooksAction,
  reorderLibraryAction,
  reorderShelfBooksAction,
  reorderShelvesAction,
  stackBooksAction,
  toggleShelfBookAction,
} from "@/app/(app)/shelf/actions";
import { dropIntent, sectionDrop, type BookcaseStatus, type DropIntent, type SectionDrop } from "@/domain/bookcase";
import { cn } from "@/lib/cn";

/**
 * Drag and drop and select mode for your own Library on the website, matching the iPhone
 * app (ios/Aurora/Shelf/BookDrag.swift, BookMenu.swift): drag a cover onto a shelf pill
 * or onto another section (Want to read, Read in 2024, Read, date unknown…) to move it there;
 * in Custom order, drop a cover on another in the same section (or on a custom shelf)
 * on another to move it there; drag shelf pills to arrange them; Select to act on several.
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
  toggle: (entryId: string) => void;
  toast: (text: string) => void;
  /** Ask for the day a dropped book was read. */
  pickDate: (book: DragBook, suggested: string) => void;
  /** Library section of each book shown (entry id -> section key), for stacking. */
  sectionOf: Record<string, string>;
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
  sectionOf = {},
}: {
  children: React.ReactNode;
  sectionOf?: Record<string, string>;
  shelves: { id: string; name: string }[];
}) {
  const [dragging, setDragging] = useState<DragBook | null>(null);
  const [selecting, setSelectingState] = useState(false);
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [message, setMessage] = useState<string | null>(null);
  const [dating, setDating] = useState<{ book: DragBook; suggested: string } | null>(null);

  useEffect(() => {
    if (!message) return;
    const t = setTimeout(() => setMessage(null), 2500);
    return () => clearTimeout(t);
  }, [message]);

  // A drag cancelled outside the window never reaches a target; drop the tray anyway.
  useEffect(() => {
    if (!dragging) return;
    const end = () => setDragging(null);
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
      toggle: (id) =>
        setSelected((s) => {
          const next = new Set(s);
          if (next.has(id)) next.delete(id);
          else next.add(id);
          return next;
        }),
      toast: setMessage,
      pickDate: (book, suggested) => setDating({ book, suggested }),
      sectionOf,
    }),
    [dragging, selecting, selected, sectionOf],
  );

  return (
    <Ctx.Provider value={value}>
      {children}
      {dating && <FinishDateDialog {...dating} onClose={() => setDating(null)} toast={setMessage} />}
      <div className="pointer-events-none fixed inset-x-0 bottom-4 z-40 flex flex-col items-center gap-2 px-3">
        {message && (
          <p
            role="status"
            className="glass pointer-events-auto rounded-full px-4 py-2 text-sm font-medium text-ink shadow-lg"
          >
            {message}
          </p>
        )}
        {selecting && <SelectionBar shelves={shelves} />}
      </div>
    </Ctx.Provider>
  );
}

/** A shelf pill that takes a dragged book, and can itself be dragged to arrange shelves. */
export function ShelfPillTarget({
  shelfId,
  name,
  shelfIds,
  children,
}: {
  shelfId: string;
  name: string;
  /** Every shelf in order, for rearranging. */
  shelfIds: string[];
  children: React.ReactNode;
}) {
  const lib = useLibrary();
  const [over, setOver] = useState(false);
  const [, start] = useTransition();
  if (!lib) return <>{children}</>;
  return (
    <span
      className={cn(
        "inline-flex shrink-0 rounded-full transition",
        lib.dragging && "ring-1 ring-accent/60 ring-dashed",
        over && "scale-105 ring-2 ring-accent",
      )}
      draggable={!lib.selecting}
      onDragStart={(e) => {
        e.dataTransfer.setData("application/x-aurora-shelf", shelfId);
        e.dataTransfer.effectAllowed = "move";
      }}
      onDragOver={(e) => {
        const types = e.dataTransfer.types;
        if (types.includes(MIME) || types.includes("application/x-aurora-shelf")) {
          e.preventDefault();
          setOver(true);
        }
      }}
      onDragLeave={() => setOver(false)}
      onDrop={(e) => {
        e.preventDefault();
        setOver(false);
        const movedShelf = e.dataTransfer.getData("application/x-aurora-shelf");
        if (movedShelf) {
          if (movedShelf === shelfId) return;
          const next = shelfIds.filter((id) => id !== movedShelf);
          const from = shelfIds.indexOf(movedShelf);
          const to = next.indexOf(shelfId);
          next.splice(from < shelfIds.indexOf(shelfId) ? to + 1 : to, 0, movedShelf);
          start(async () => {
            const { ok } = await reorderShelvesAction(form({ shelfIds: JSON.stringify(next) }));
            lib.toast(ok ? "Shelves rearranged" : "Couldn't save that order. Try again.");
          });
          return;
        }
        const book = readDrag(e);
        lib.setDragging(null);
        if (!book) return;
        start(async () => {
          await toggleShelfBookAction(form({ shelfId, entryId: book.entryId, bookId: book.bookId, on: "true" }));
          lib.toast(`Added to ${name}`);
        });
      }}
    >
      {children}
    </span>
  );
}

/** The books a tile can be rearranged among: its Library section, or a custom shelf. */
export interface Arrange {
  ids: string[];
  /** The custom shelf being arranged; null = your Library section. */
  shelfId: string | null;
}

/** Whether two books sit in the same Library section, so they can be stacked. */
function sameSection(lib: LibraryState, a: string | undefined, b: string): boolean {
  return !!a && a !== b && lib.sectionOf[a] != null && lib.sectionOf[a] === lib.sectionOf[b];
}

/** Where the pointer sits over a tile, as fractions of its size. */
function pointerAt(e: React.DragEvent<HTMLElement>): { x: number; y: number } {
  const r = e.currentTarget.getBoundingClientRect();
  return { x: r.width ? (e.clientX - r.left) / r.width : 0.5, y: r.height ? (e.clientY - r.top) / r.height : 0.5 };
}

/**
 * Wraps one book tile: makes it draggable, a reorder target (Custom order), a stack target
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
  // Only a book from the same section (or shelf) is rearranged or stacked here; one from
  // another section passes through to this section, which moves it.
  const arranging = (entryId: string | undefined) => !!arrange && !!entryId && arrange.ids.includes(entryId);
  const stacking = (entryId: string | undefined) => sameSection(lib, entryId, book.entryId);
  const intentFor = (e: React.DragEvent<HTMLElement>, entryId: string | undefined): DropIntent | null => {
    const canStack = stacking(entryId);
    if (!arranging(entryId) && !canStack) return null;
    const { x, y } = pointerAt(e);
    const it = dropIntent(x, y, vertical, canStack);
    // Without Custom order, the edges do nothing; only the center (stack) does.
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
        // A same-section book is handled here, never passed on to the section.
        e.preventDefault();
        const next = intentFor(e, id);
        if (next !== intent) setIntent(next);
      }}
      onDragLeave={(e) => {
        if (e.currentTarget.contains(e.relatedTarget as Node | null)) return;
        setIntent(null);
      }}
      onDrop={(e) => {
        setIntent(null);
        const moved = readDrag(e);
        if (!moved || moved.entryId === book.entryId) return;
        if (!arranging(moved.entryId) && !stacking(moved.entryId)) return;
        e.preventDefault();
        lib.setDragging(null);
        const it = intentFor(e, moved.entryId);
        if (it === "stack") {
          start(async () => {
            const { ok } = await stackBooksAction(
              form({ entryIds: JSON.stringify([book.entryId, moved.entryId]), stackId: book.stackId ?? "" }),
            );
            lib.toast(ok ? "Stacked" : "Couldn't stack those. Try again.");
          });
          return;
        }
        if (!it || !arrange) return;
        const next = arrange.ids.filter((id) => id !== moved.entryId);
        const at = next.indexOf(book.entryId);
        next.splice(it === "after" ? at + 1 : at, 0, moved.entryId);
        if (next.every((id, i) => id === arrange.ids[i])) return;
        start(async () => {
          const { ok } = arrange.shelfId
            ? await reorderShelfBooksAction(form({ shelfId: arrange.shelfId, entryIds: JSON.stringify(next) }))
            : await reorderLibraryAction(form({ entryIds: JSON.stringify(next) }));
          if (!ok) lib.toast("Couldn't save that order. Try again.");
        });
      }}
      onClickCapture={(e) => {
        if (!lib.selecting) return;
        e.preventDefault();
        e.stopPropagation();
        lib.toggle(book.entryId);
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
      {lib.selecting && (
        <span
          aria-hidden
          className={cn(
            "pointer-events-none absolute right-1.5 top-1.5 z-20 grid size-6 place-items-center rounded-full border-2 text-xs font-bold",
            on ? "border-transparent bg-primary text-primary-ink" : "border-white/85 bg-black/35",
          )}
        >
          {on ? "✓" : ""}
        </span>
      )}
    </div>
  );
}

/** A stack tile in your Library: drop a cover from the same section on it to add it. */
export function StackDropTarget({
  stackId,
  memberId,
  children,
}: {
  stackId: string;
  /** Any book in the stack, to tell its section. */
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
        if (!e.dataTransfer.types.includes(MIME) || !sameSection(lib, lib.dragging?.entryId, memberId)) return;
        e.preventDefault();
        setOver(true);
      }}
      onDragLeave={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setOver(false);
      }}
      onDrop={(e) => {
        setOver(false);
        const moved = readDrag(e);
        if (!moved || !sameSection(lib, moved.entryId, memberId)) return;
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

export function SelectToggle() {
  const lib = useLibrary();
  if (!lib) return null;
  return (
    <button
      type="button"
      onClick={() => lib.setSelecting(!lib.selecting)}
      aria-pressed={lib.selecting}
      className={cn(
        "rounded-full border px-3 py-1 text-sm font-medium transition-colors",
        lib.selecting
          ? "border-transparent bg-primary text-primary-ink"
          : "glass border-line text-ink-muted hover:text-ink",
      )}
    >
      {lib.selecting ? "Done" : "Select"}
    </button>
  );
}

function SelectionBar({ shelves }: { shelves: { id: string; name: string }[] }) {
  const lib = useLibrary()!;
  const [pending, start] = useTransition();
  const [confirm, setConfirm] = useState(false);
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

  const select = "glass h-10 rounded-full border border-line px-3 text-sm text-ink disabled:opacity-50";
  return (
    <div className="glass pointer-events-auto flex w-full max-w-xl flex-wrap items-center gap-2 rounded-3xl p-2.5 shadow-xl">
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
      {shelves.length > 0 && (
        <select
          aria-label="Add to shelf"
          className={select}
          disabled={!count || pending}
          value=""
          onChange={(e) => {
            const shelf = shelves.find((s) => s.id === e.target.value);
            if (shelf) run(addBooksToShelfAction, { shelfId: shelf.id }, `Added ${n} to ${shelf.name}`);
          }}
        >
          <option value="">Add to shelf…</option>
          {shelves.map((s) => (
            <option key={s.id} value={s.id}>
              {s.name}
            </option>
          ))}
        </select>
      )}
      <button
        type="button"
        disabled={count < 2 || pending}
        onClick={() => {
          const sections = new Set(ids.map((id) => lib.sectionOf[id]));
          if (sections.size !== 1 || sections.has(undefined as never)) {
            lib.toast("Pick books from one section to stack them.");
            return;
          }
          run(stackBooksAction, {}, `Stacked ${n}`);
        }}
        className="h-10 rounded-full px-3 text-sm font-medium text-ink disabled:opacity-50"
      >
        Stack
      </button>
      {confirm ? (
        <button
          type="button"
          disabled={!count || pending}
          onClick={() => run(removeBooksAction, {}, `Removed ${n}`)}
          className="h-10 rounded-full bg-danger px-4 text-sm font-medium text-white disabled:opacity-50"
        >
          Remove {n}?
        </button>
      ) : (
        <button
          type="button"
          disabled={!count || pending}
          onClick={() => setConfirm(true)}
          className="h-10 rounded-full px-3 text-sm font-medium text-danger disabled:opacity-50"
        >
          Remove
        </button>
      )}
    </div>
  );
}

/** The reader's own calendar day, YYYY-MM-DD. */
function localToday(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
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
  const [over, setOver] = useState(false);
  const [, start] = useTransition();
  const drop = (book: DragBook | null): SectionDrop | null =>
    book ? sectionDrop(sectionKey, { status: book.status as BookcaseStatus, finished_on: book.finishedOn ?? null }, localToday()) : null;

  return (
    <section
      {...rest}
      className={cn(className, "rounded-2xl transition", over && "bg-accent/10 outline-2 outline-dashed outline-accent outline-offset-8")}
      onDragOver={(e) => {
        if (!lib || lib.selecting || !e.dataTransfer.types.includes(MIME)) return;
        // Reordering a custom shelf happens on the covers themselves.
        if (lib.dragging && !drop(lib.dragging)) return;
        e.preventDefault();
        setOver(true);
      }}
      onDragLeave={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget as Node | null)) setOver(false);
      }}
      onDrop={(e) => {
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

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="finish-date-title"
      className="fixed inset-0 z-50 grid place-items-center bg-black/50 p-4"
      onClick={(e) => e.target === e.currentTarget && onClose()}
      onKeyDown={(e) => e.key === "Escape" && onClose()}
    >
      <form
        className="glass flex w-full max-w-sm flex-col gap-4 rounded-2xl border border-line p-5"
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
          autoFocus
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
              className="h-10 rounded-full bg-primary px-4 text-sm font-semibold text-primary-ink disabled:opacity-50"
            >
              Save
            </button>
          </div>
        </div>
      </form>
    </div>
  );
}
