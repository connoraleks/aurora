"use client";

import { useRouter } from "next/navigation";
import { createContext, useCallback, useContext, useEffect, useMemo, useState, useTransition } from "react";
import { moveKeepsakeAction, setKeepsakeAction } from "@/app/(app)/keepsake-actions";
import { KEEPSAKE_INFO, nearestTile, placeKeepsake, type Keepsake, type KeepsakeSpot, type KeepsakeSpots, type ShelfTile } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";

/**
 * Dragging keepsakes on your own bookcase (your Library and your profile), the way books are
 * dragged: pick one up and let it go between any two books, on this shelf or another. A bar
 * shows where it will stand; on a shelf's title, or a folded shelf, it goes to the end. The
 * iPhone app does the same (ios/Aurora/Shelf/KeepsakeDrag.swift); where it lands is worked
 * out by placeKeepsake in src/domain/shelf-look.ts.
 */

const MIME = "application/x-aurora-keepsake";

interface Carried {
  keepsake: Keepsake;
  /** The section it was picked up from. */
  from: string;
}

interface KeepsakeDragState {
  keepsakes: readonly Keepsake[];
  spots: KeepsakeSpots;
  /** The sections a keepsake can stand in. */
  sections: ReadonlySet<string>;
  carried: Carried | null;
  carry: (c: Carried | null) => void;
  /** The keepsake whose move is being saved. */
  moving: Keepsake | null;
  drop: (carried: Carried, spot: KeepsakeSpot, title: string) => void;
  /** From its menu: stand at the end of a shelf, or (null) find one by itself. */
  move: (keepsake: Keepsake, shelf: { key: string; title: string } | null) => void;
  putAway: (keepsake: Keepsake) => void;
}

const Ctx = createContext<KeepsakeDragState | null>(null);

/** Around your own bookcase. Without it keepsakes stay put (someone else's profile). */
export function KeepsakeDragProvider({ keepsakes, spots, sections, children }: { keepsakes: Keepsake[]; spots: KeepsakeSpots; sections: string[]; children: React.ReactNode }) {
  const router = useRouter();
  const [carried, carry] = useState<Carried | null>(null);
  const [saving, setSaving] = useState<Keepsake | null>(null);
  const [pending, start] = useTransition();
  const [message, setMessage] = useState<string | null>(null);

  useEffect(() => {
    if (!message) return;
    const t = setTimeout(() => setMessage(null), 2500);
    return () => clearTimeout(t);
  }, [message]);

  /** Saves a change to a keepsake, then says what happened (if there's anything to say). */
  const save = useCallback(
    (keepsake: Keepsake, change: () => Promise<{ error?: string }>, said: string | null) => {
      setSaving(keepsake);
      start(async () => {
        const { error } = await change().catch(() => ({ error: "Couldn't save that. Try again." }));
        if (error) return setMessage(error);
        if (said) setMessage(said);
        router.refresh();
      });
    },
    [router],
  );
  const changes = useMemo<Pick<KeepsakeDragState, "drop" | "move" | "putAway">>(() => {
    const nameOf = (k: Keepsake) => KEEPSAKE_INFO[k].name;
    return {
      drop: ({ keepsake: k, from }, spot, title) => save(k, () => moveKeepsakeAction(k, spot), spot.section !== from ? `${nameOf(k)} moved to ${title}` : null),
      move: (k, shelf) =>
        save(k, () => moveKeepsakeAction(k, shelf && { section: shelf.key }), shelf ? `${nameOf(k)} moved to ${shelf.title}` : `${nameOf(k)} finds its own shelf now`),
      putAway: (k) => save(k, () => setKeepsakeAction(k, false), `${nameOf(k)} put away`),
    };
  }, [save]);

  const value = useMemo<KeepsakeDragState>(
    () => ({ keepsakes, spots, sections: new Set(sections), carried, carry, moving: pending ? saving : null, ...changes }),
    [keepsakes, spots, sections, carried, pending, saving, changes],
  );
  return (
    <Ctx.Provider value={value}>
      {children}
      {message && (
        <div className="pointer-events-none fixed inset-x-0 bottom-4 z-40 flex justify-center px-3">
          <p role="status" className="glass rounded-full px-4 py-2 text-sm font-medium text-ink shadow-lg">
            {message}
          </p>
        </div>
      )}
    </Ctx.Provider>
  );
}

/** What a keepsake's menu can do; null off your own bookcase, where it has none. */
export function useKeepsakeChanges(): Pick<KeepsakeDragState, "move" | "putAway"> | null {
  return useContext(Ctx);
}

/** What makes a keepsake draggable, for the element that draws it; nothing off your own bookcase. */
export function useKeepsakeDrag(keepsake: Keepsake, section: string): { props: React.HTMLAttributes<HTMLElement>; faded: boolean } {
  const ctx = useContext(Ctx);
  if (!ctx) return { props: {}, faded: false };
  return {
    faded: ctx.carried?.keepsake === keepsake || ctx.moving === keepsake,
    props: {
      draggable: true,
      onDragStart: (e) => {
        e.dataTransfer.setData(MIME, keepsake);
        e.dataTransfer.effectAllowed = "move";
        ctx.carry({ keepsake, from: section });
      },
      onDragEnd: () => ctx.carry(null),
    },
  };
}

/** Where a carried keepsake would land: a bar between two tiles, or the end of the shelf. */
type Mark = "end" | { left: number; top: number; height: number };

const sameMark = (a: Mark | null, b: Mark | null) =>
  a === b || (!!a && !!b && a !== "end" && b !== "end" && a.left === b.left && a.top === b.top && a.height === b.height);

/**
 * Lets a section take keepsakes. The grid inside is marked `data-shelf-tiles` and each of its
 * tiles `data-tile` (an id) or `data-keepsake`; the nearest tile to the pointer decides, so
 * the gaps between books and the empty end of a row count too. The handlers return true when
 * the drag is a keepsake (so a section that also takes books knows to leave it).
 */
export function useKeepsakeDrop(sectionKey: string, title: string) {
  const ctx = useContext(Ctx);
  const [mark, setMark] = useState<Mark | null>(null);
  const carried = ctx?.carried ?? null;
  const show = (next: Mark | null) => setMark((current) => (sameMark(current, next) ? current : next));

  const landing = (e: React.DragEvent<HTMLElement>): { spot: KeepsakeSpot; mark: Mark } | null => {
    if (!ctx || !carried || !ctx.sections.has(sectionKey)) return null;
    const section = e.currentTarget;
    const list = section.querySelector<HTMLElement>("[data-shelf-tiles]");
    const items = list ? [...list.querySelectorAll<HTMLElement>(":scope > [data-tile], :scope > [data-keepsake]")] : [];
    const tiles = items.map((li): ShelfTile => (li.dataset.keepsake ? { keepsake: li.dataset.keepsake as Keepsake } : { id: li.dataset.tile! }));
    const area = list?.getBoundingClientRect();
    const boxes = items.map((li) => li.getBoundingClientRect());
    // On the title, or folded shut: the end of the shelf.
    const beside = area && area.height > 0 && e.clientY >= area.top - 8 ? nearestTile(boxes, e.clientX, e.clientY) : null;
    const spot = placeKeepsake(ctx, carried.keepsake, sectionKey, tiles, beside ? beside.index + (beside.after ? 1 : 0) : tiles.length);
    if (!spot) return null;
    if (!beside) return { spot, mark: "end" };
    const box = boxes[beside.index];
    const gap = parseFloat(getComputedStyle(list!).columnGap) || 0;
    const origin = section.getBoundingClientRect();
    const x = beside.after ? box.right + gap / 2 : box.left - gap / 2;
    return { spot, mark: { left: x - origin.left - 2, top: box.top - origin.top, height: box.height } };
  };

  return {
    /** Outline the whole section: it will go to the end. */
    toEnd: mark === "end",
    bar: mark && mark !== "end" ? <span aria-hidden className="pointer-events-none absolute z-20 w-1 rounded-full bg-accent outline outline-white/70" style={mark} /> : null,
    over: (e: React.DragEvent<HTMLElement>): boolean => {
      if (!e.dataTransfer.types.includes(MIME)) return false;
      const to = landing(e);
      if (to) {
        e.preventDefault();
        e.dataTransfer.dropEffect = "move";
      }
      show(to?.mark ?? null);
      return true;
    },
    leave: (e: React.DragEvent<HTMLElement>) => {
      if (!e.currentTarget.contains(e.relatedTarget as Node | null)) show(null);
    },
    drop: (e: React.DragEvent<HTMLElement>): boolean => {
      if (!e.dataTransfer.types.includes(MIME)) return false;
      const to = landing(e);
      show(null);
      if (ctx && carried && to) {
        e.preventDefault();
        ctx.drop(carried, to.spot, title);
      }
      ctx?.carry(null);
      return true;
    },
  };
}

/** The outline of a section something will be dropped into, as when a book is moved there. */
export const sectionOutline = "bg-accent/10 outline-2 outline-dashed outline-accent outline-offset-8";

/** A section of your own bookcase that takes keepsakes but not books (a series, an author, your profile's shelves). */
export function KeepsakeSection({ sectionKey, title, children, className, ...rest }: { sectionKey: string; title: string } & React.HTMLAttributes<HTMLElement>) {
  const keepsakes = useKeepsakeDrop(sectionKey, title);
  return (
    <section
      {...rest}
      className={cn(className, "relative rounded-2xl transition", keepsakes.toEnd && sectionOutline)}
      onDragOver={keepsakes.over}
      onDragLeave={keepsakes.leave}
      onDrop={keepsakes.drop}
    >
      {children}
      {keepsakes.bar}
    </section>
  );
}
