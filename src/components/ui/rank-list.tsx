"use client";

import { use, useEffect, useLayoutEffect, useRef, type ReactNode } from "react";
import { makesRoom, placeAt, reach } from "@/domain/row-places";
import { cn } from "@/lib/cn";
import { land, SettleContext, springs, standsStill } from "./flights";
import { Cross } from "./menu-icons";

export interface RankItem {
  id: string;
  /** Names it for screen readers: "Move Dune". */
  title: string;
  /** The cover and the words, which can be a link. */
  content: ReactNode;
}

/** Held this long, a finger lifts the row; a quicker one scrolls the page. */
const HOLD_MS = 220;
/** This close to the top or bottom of the window (the header and a phone's tab bar), a held row scrolls the page. */
const EDGE = 120;

interface Drag {
  id: string;
  row: HTMLElement;
  rows: HTMLElement[];
  places: HTMLElement[];
  pointer: number;
  /** Lifts as soon as it moves: a mouse, or a handle that is a button too. A finger elsewhere holds first. */
  quick: boolean;
  /** Where the pointer went down, and is now; the page's scroll then; the row's own offset then. */
  x: number;
  y: number;
  now: number;
  scroll: number;
  offset: number;
  from: number;
  at: number;
  /** How much of the list each row takes, the gap under it included. */
  tall: number[];
  /** How far it leans the way it's going; null for one that stays level. */
  tilt: number | null;
  lifted: boolean;
  timer: number;
  frame: number;
}

/**
 * Rows that are put in order by hand: `list` goes on the `<ol>` with `hands`, each row has
 * `data-row={id}` and its handle `data-grip={id}`. A row lifts right away by its handle or under
 * a mouse. A handle that opens a menu too says `data-menu`: a tap on it is still a tap. `cards`
 * can also be lifted by holding a finger anywhere on them, and lean as they go.
 */
function useRows(ids: string[], onMove: (id: string, place: number) => void, options: { cards: boolean }) {
  const list = useRef<HTMLOListElement>(null);
  const drag = useRef<Drag | null>(null);
  const dropped = useRef(0);
  /** The handle the keyboard is on: moving its row can take the keyboard's place away. */
  const holding = useRef<string | null>(null);
  const settle = use(SettleContext);
  const order = ids.join();

  // The list changed under the hand (the page loaded again): the row is let go.
  useLayoutEffect(
    () => () => {
      if (drag.current) stop(drag.current);
      drag.current = null;
    },
    [order],
  );

  // Drawn in the new order: what the drag moved by hand goes back to standing by itself.
  useLayoutEffect(() => {
    if (!drag.current?.lifted) tidy(list.current);
    if (holding.current) list.current?.querySelector<HTMLElement>(`button[data-grip="${holding.current}"], [data-grip="${holding.current}"] button`)?.focus();
    holding.current = null;
  });

  useEffect(() => {
    const ol = list.current!;
    // Once a row is up the finger moves it, not the page. React's own touchmove can't say so.
    const stay = (e: TouchEvent) => drag.current?.lifted && e.preventDefault();
    ol.addEventListener("touchmove", stay, { passive: false });
    return () => ol.removeEventListener("touchmove", stay);
  }, []);

  function down(e: React.PointerEvent) {
    const target = e.target as Element;
    const row = target.closest<HTMLElement>("[data-row]");
    if (!row || drag.current || e.button !== 0 || ids.length < 2 || target.closest("[data-leave]")) return;
    // Something is being typed in the row.
    if (row.contains(target.closest("form"))) return;
    const grip = target.closest<HTMLElement>("[data-grip]");
    const mouse = e.pointerType === "mouse";
    // By a finger, the rest of the row scrolls the page.
    if (!grip && !mouse && !options.cards) return;
    const id = row.dataset.row!;
    const from = ids.indexOf(id);
    const d: Drag = {
      id, row, from, at: from,
      rows: [...list.current!.querySelectorAll<HTMLElement>("[data-row]")],
      places: [...list.current!.querySelectorAll<HTMLElement>("[data-place]")],
      pointer: e.pointerId, quick: mouse || grip?.dataset.menu !== undefined,
      x: e.clientX, y: e.clientY, now: e.clientY, scroll: window.scrollY, offset: 0,
      tall: [], tilt: options.cards ? 0 : null, lifted: false, timer: 0, frame: 0,
    };
    drag.current = d;
    if (grip && grip.dataset.menu === undefined) lift(d);
    else if (!d.quick) d.timer = window.setTimeout(() => lift(d), HOLD_MS);
  }

  function move(e: React.PointerEvent) {
    const d = drag.current;
    if (!d || e.pointerId !== d.pointer) return;
    if (!d.lifted) {
      const far = Math.hypot(e.clientX - d.x, e.clientY - d.y);
      if (d.quick && far > 4) lift(d);
      else if (!d.quick && far > 8) end(e);
      if (!d.lifted) return;
    }
    if (d.tilt !== null) d.tilt = 0.7 * d.tilt + 0.3 * (e.clientY - d.now);
    d.now = e.clientY;
    follow(d);
  }

  function end(e: React.PointerEvent) {
    const d = drag.current;
    if (!d || e.pointerId !== d.pointer) return;
    stop(d);
    drag.current = null;
    if (!d.lifted) return;
    dropped.current = Date.now();
    // The browser took the touch for something else: back where it was.
    if (e.type !== "pointercancel" && d.at !== d.from) onMove(d.id, d.at);
    else settle(() => tidy(list.current));
  }

  return {
    list,
    /** By the keyboard or a menu, which keeps its place on the row's handle. */
    step(id: string, to: number) {
      if (to < 0 || to >= ids.length || to === ids.indexOf(id)) return;
      holding.current = id;
      onMove(id, to);
    },
    hands: {
      onPointerDown: down,
      onPointerMove: move,
      onPointerUp: end,
      onPointerCancel: end,
      onDragStart: (e: React.DragEvent) => e.preventDefault(),
      onContextMenu: (e: React.MouseEvent) => {
        if (drag.current) e.preventDefault();
      },
      onClickCapture: (e: React.MouseEvent) => {
        // Letting go of a row isn't a tap on the link inside it.
        if (Date.now() - dropped.current > 250) return;
        e.preventDefault();
        e.stopPropagation();
      },
    },
  };
}

/**
 * Books in order, moved by hand. The numbers stay where they are and the books slide between
 * them. A row lifts right away by its handle or under a mouse, and after a short hold anywhere
 * else, so a quick swipe still scrolls. The handle takes the arrow keys too. Goes inside a
 * `Flights` (flights.tsx), which is what makes everything else on the page settle around it.
 */
export function RankList({
  label,
  items,
  next,
  onMove,
  onLeaveOut,
}: {
  label: string;
  items: RankItem[];
  /** What the empty place after the last one says; null when there's nothing left to put there. */
  next: string | null;
  /** To another place; 0 is first. */
  onMove: (id: string, place: number) => void;
  onLeaveOut: (id: string) => void;
}) {
  const { list, hands, step } = useRows(items.map((x) => x.id), onMove, { cards: true });
  return (
    <ol ref={list} aria-label={label} className="relative grid auto-rows-fr gap-2" {...hands}>
      {items.map((item, i) => (
        <li key={item.id} className="flex min-w-0 items-center gap-3">
          <Place n={i + 1} />
          <div
            data-block={`row:${item.id}`}
            data-row={item.id}
            className="relative flex min-w-0 flex-1 touch-pan-y items-center self-stretch rounded-lg border border-line bg-surface-raised p-2 select-none [-webkit-touch-callout:none] transition-[scale,rotate,box-shadow,border-color] duration-200 data-lifted:z-[8] data-lifted:scale-[1.035] data-lifted:border-line-strong data-lifted:shadow-md [&_a]:[-webkit-user-drag:none]"
          >
            <div className="min-w-0 flex-1">{item.content}</div>
            <div data-enter className="flex shrink-0 self-stretch text-ink-faint">
              <button
                type="button"
                data-leave
                onClick={() => onLeaveOut(item.id)}
                aria-label={`Leave out ${item.title}`}
                className="grid w-10 place-items-center rounded-md hover:text-ink"
              >
                <Cross className="size-4" />
              </button>
              {(items.length > 1 || next !== null) && (
                <button
                  type="button"
                  data-grip={item.id}
                  aria-label={`Move ${item.title}. Place ${i + 1} of ${items.length}. Use the up and down arrow keys.`}
                  onKeyDown={(e) => {
                    const to = { ArrowUp: i - 1, ArrowDown: i + 1, Home: 0, End: items.length - 1 }[e.key];
                    if (to === undefined) return;
                    e.preventDefault();
                    step(item.id, to);
                  }}
                  className="grid w-11 cursor-grab touch-none place-items-center rounded-md hover:text-ink active:cursor-grabbing"
                >
                  <Handle />
                </button>
              )}
            </div>
          </div>
        </li>
      ))}
      {next !== null && (
        <li className="flex min-h-[5.5rem] min-w-0 items-center gap-3">
          <Place n={items.length + 1} />
          <span className="grid flex-1 place-items-center self-stretch rounded-lg border border-dashed border-line-strong px-3 text-center text-[15px] text-ink-muted">
            {next}
          </span>
        </li>
      )}
    </ol>
  );
}

/**
 * A list's own rows in order, which can be of different heights and carry more than a book (a
 * shelf's books with their notes). A finger moves a row by its handle, which `row` draws, and a
 * mouse by any part of it. `HandledRows` in ios/Aurora/Design/RankList.swift is the iPhone's.
 * Goes inside a `Flights` too.
 */
export function HandledRows<Item>({
  items,
  id,
  onMove,
  row,
}: {
  items: Item[];
  id: (item: Item) => string;
  /** To another place; 0 is first. */
  onMove: (id: string, place: number) => void;
  /** What's in a row. Its handle goes in a `RowHandle`; `move` is for the ways that aren't by hand. */
  row: (item: Item, index: number, move: (to: number) => void) => ReactNode;
}) {
  const ids = items.map(id);
  const { list, hands, step } = useRows(ids, onMove, { cards: false });
  return (
    <ol ref={list} className="relative flex flex-col divide-y divide-line" {...hands}>
      {items.map((item, i) => (
        <li
          key={ids[i]}
          data-block={`row:${ids[i]}`}
          data-row={ids[i]}
          className="relative flex items-start gap-3 py-3 not-has-[form]:select-none transition-[scale,rotate,box-shadow,background-color] duration-200 data-lifted:z-[8] data-lifted:scale-[1.02] data-lifted:rounded-lg data-lifted:border-transparent data-lifted:bg-surface-raised data-lifted:shadow-[0_0_0_8px_var(--surface-raised),0_14px_30px_-4px_rgb(0_0_0/0.35)] [&_a]:[-webkit-user-drag:none]"
        >
          {row(item, i, (to) => step(ids[i], to))}
        </li>
      ))}
    </ol>
  );
}

/** Where a finger takes hold of a row in `HandledRows`. What's in it is a button of its own: a tap opens its menu. */
export function RowHandle({ id, children }: { id: string; children: ReactNode }) {
  return (
    <span data-grip={id} data-menu className="cursor-grab touch-none active:cursor-grabbing">
      {children}
    </span>
  );
}

/** The two lines that say a row can be moved. */
export function Handle() {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-5" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
      <path d="M4 7h12M4 13h12" />
    </svg>
  );
}

function Place({ n }: { n: number }) {
  return (
    <span
      data-place
      className={cn(
        "w-7 shrink-0 text-center font-display text-2xl font-semibold transition-[scale,color] duration-200 data-hot:scale-125 data-hot:text-ink",
        n === 1 ? "text-accent" : "text-ink-faint",
      )}
    >
      {n}
    </span>
  );
}

/** Takes back what a drag set by hand. */
function tidy(list: HTMLElement | null) {
  for (const el of list?.querySelectorAll<HTMLElement>("[data-row], [data-place]") ?? []) {
    delete el.dataset.lifted;
    delete el.dataset.hot;
    for (const style of ["transform", "transition", "rotate"]) el.style.removeProperty(style);
  }
}

function stop(d: Drag) {
  window.clearTimeout(d.timer);
  cancelAnimationFrame(d.frame);
}

function lift(d: Drag) {
  const still = standsStill();
  d.lifted = true;
  d.y = d.now;
  d.scroll = window.scrollY;
  // Each one down to where the next starts. After the last there's nothing to make room for.
  d.tall = d.rows.map((row, i) => (d.rows[i + 1] ? d.rows[i + 1].offsetTop - row.offsetTop : row.offsetHeight + gap(d.rows)));
  // Its menu, if it was open, stays behind.
  d.row.querySelector<HTMLElement>('[data-grip] [aria-expanded="true"]')?.click();
  d.row.setPointerCapture(d.pointer);
  // Still sliding from the last move: carry on from where each one is seen.
  const seen = d.rows.map((row) => row.getBoundingClientRect().top);
  d.rows.forEach(land);
  d.rows.forEach((row, i) => {
    const offset = seen[i] - row.getBoundingClientRect().top;
    if (row === d.row) d.offset = offset;
    else if (Math.abs(offset) > 1) row.style.transform = `translateY(${offset}px)`;
  });
  d.row.dataset.lifted = "";
  if (d.places[d.at]) d.places[d.at].dataset.hot = "";
  void d.row.offsetHeight;
  for (const row of d.rows) {
    if (row === d.row) continue;
    row.style.transition = still ? "none" : `transform 380ms ${springs()}`;
    row.style.removeProperty("transform");
  }
  navigator.vibrate?.(8);
  follow(d);
  d.frame = requestAnimationFrame(() => scrollAtEdges(d));
}

/** Between one row and the next. */
const gap = ([a, b]: HTMLElement[]) => b.offsetTop - a.offsetTop - a.offsetHeight;

/** Puts the held row under the pointer, and the others out of its way. */
function follow(d: Drag) {
  const { up, down } = reach(d.from, d.tall);
  let y = d.offset + d.now - d.y + window.scrollY - d.scroll;
  // Gives a little past the first and last place.
  if (y < -up) y = -up + (y + up) * 0.25;
  if (y > down) y = down + (y - down) * 0.25;
  d.row.style.transform = `translateY(${y}px)`;
  if (d.tilt !== null && !standsStill()) d.row.style.rotate = `${Math.max(-2, Math.min(2, d.tilt * 0.2))}deg`;
  const at = placeAt(d.from, y, d.tall);
  if (at === d.at) return;
  if (d.places[at]) {
    delete d.places[d.at].dataset.hot;
    d.places[at].dataset.hot = "";
  }
  d.at = at;
  navigator.vibrate?.(5);
  d.rows.forEach((row, i) => {
    if (i === d.from) return;
    const shift = makesRoom(i, d.from, at, d.tall[d.from]);
    row.style.transform = shift ? `translateY(${shift}px)` : "";
  });
}

/** Held near the top or bottom of the window, the page goes along while there are places that way. */
function scrollAtEdges(d: Drag) {
  const over = d.now < EDGE ? d.now - EDGE : d.now > window.innerHeight - EDGE ? d.now - window.innerHeight + EDGE : 0;
  // Only once it's on its way there: a row can be picked up at the edge.
  if (over !== 0 && over < 0 === d.now < d.y && d.now !== d.y && (over < 0 ? d.at > 0 : d.at < d.rows.length - 1)) {
    window.scrollBy({ top: over / 8, behavior: "instant" });
    follow(d);
  }
  d.frame = requestAnimationFrame(() => scrollAtEdges(d));
}
