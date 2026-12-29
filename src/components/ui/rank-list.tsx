"use client";

import { use, useEffect, useLayoutEffect, useRef, type ReactNode } from "react";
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
  mouse: boolean;
  /** Where the pointer went down, and is now; the page's scroll then; the row's own offset then. */
  x: number;
  y: number;
  now: number;
  scroll: number;
  offset: number;
  from: number;
  at: number;
  step: number;
  tilt: number;
  lifted: boolean;
  timer: number;
  frame: number;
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
  const list = useRef<HTMLOListElement>(null);
  const drag = useRef<Drag | null>(null);
  const dropped = useRef(0);
  /** The handle the arrow keys are on: moving its row can take the keyboard's place away. */
  const holding = useRef<string | null>(null);
  const settle = use(SettleContext);

  // Drawn in the new order: what the drag moved by hand goes back to standing by itself.
  useLayoutEffect(() => {
    if (!drag.current?.lifted) tidy(list.current);
    if (holding.current) list.current?.querySelector<HTMLElement>(`[data-grip="${holding.current}"]`)?.focus();
    holding.current = null;
  });

  useEffect(() => {
    const ol = list.current!;
    // Once a row is up the finger moves it, not the page. React's own touchmove can't say so.
    const stay = (e: TouchEvent) => drag.current?.lifted && e.preventDefault();
    ol.addEventListener("touchmove", stay, { passive: false });
    return () => {
      ol.removeEventListener("touchmove", stay);
      if (drag.current) stop(drag.current);
      drag.current = null;
    };
  }, []);

  function down(e: React.PointerEvent) {
    const target = e.target as Element;
    const row = target.closest<HTMLElement>("[data-row]");
    if (!row || drag.current || e.button !== 0 || items.length < 2 || target.closest("[data-leave]")) return;
    const id = row.dataset.row!;
    const from = items.findIndex((x) => x.id === id);
    const d: Drag = {
      id, row, from, at: from,
      rows: [...list.current!.querySelectorAll<HTMLElement>("[data-row]")],
      places: [...list.current!.querySelectorAll<HTMLElement>("[data-place]")],
      pointer: e.pointerId, mouse: e.pointerType === "mouse",
      x: e.clientX, y: e.clientY, now: e.clientY, scroll: window.scrollY, offset: 0,
      step: 0, tilt: 0, lifted: false, timer: 0, frame: 0,
    };
    drag.current = d;
    if (target.closest("[data-grip]")) lift(d);
    else if (!d.mouse) d.timer = window.setTimeout(() => lift(d), HOLD_MS);
  }

  function move(e: React.PointerEvent) {
    const d = drag.current;
    if (!d || e.pointerId !== d.pointer) return;
    if (!d.lifted) {
      const far = Math.hypot(e.clientX - d.x, e.clientY - d.y);
      if (d.mouse && far > 4) lift(d);
      else if (!d.mouse && far > 8) end(e);
      if (!d.lifted) return;
    }
    d.tilt = 0.7 * d.tilt + 0.3 * (e.clientY - d.now);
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

  return (
    <ol
      ref={list}
      aria-label={label}
      className="relative grid auto-rows-fr gap-2"
      onPointerDown={down}
      onPointerMove={move}
      onPointerUp={end}
      onPointerCancel={end}
      onContextMenu={(e) => drag.current && e.preventDefault()}
      onClickCapture={(e) => {
        // Letting go of a row isn't a tap on the link inside it.
        if (Date.now() - dropped.current > 250) return;
        e.preventDefault();
        e.stopPropagation();
      }}
    >
      {items.map((item, i) => (
        <li key={item.id} className="flex min-w-0 items-center gap-3">
          <Place n={i + 1} />
          <div
            data-block={`row:${item.id}`}
            data-row={item.id}
            className="relative flex min-w-0 flex-1 touch-pan-y items-center self-stretch rounded-lg border border-line bg-surface-raised p-2 select-none [-webkit-touch-callout:none] transition-[scale,rotate,box-shadow,border-color] duration-200 data-lifted:z-[8] data-lifted:scale-[1.035] data-lifted:border-line-strong data-lifted:shadow-md [&_a]:[-webkit-user-drag:none]"
            onDragStart={(e) => e.preventDefault()}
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
                    if (to === i || to < 0 || to >= items.length) return;
                    holding.current = item.id;
                    onMove(item.id, to);
                  }}
                  className="grid w-11 cursor-grab touch-none place-items-center rounded-md hover:text-ink active:cursor-grabbing"
                >
                  <svg aria-hidden viewBox="0 0 20 20" className="size-5" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round">
                    <path d="M4 7h12M4 13h12" />
                  </svg>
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
  d.step = d.rows[1].parentElement!.offsetTop - d.rows[0].parentElement!.offsetTop;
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
  d.places[d.at].dataset.hot = "";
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

/** Puts the held row under the pointer, and the others out of its way. */
function follow(d: Drag) {
  const last = d.rows.length - 1;
  const min = -d.from * d.step;
  const max = (last - d.from) * d.step;
  let y = d.offset + d.now - d.y + window.scrollY - d.scroll;
  // Gives a little past the first and last place.
  if (y < min) y = min + (y - min) * 0.25;
  if (y > max) y = max + (y - max) * 0.25;
  d.row.style.transform = `translateY(${y}px)`;
  if (!standsStill()) d.row.style.rotate = `${Math.max(-2, Math.min(2, d.tilt * 0.2))}deg`;
  const at = Math.max(0, Math.min(last, Math.round(d.from + y / d.step)));
  if (at === d.at) return;
  delete d.places[d.at].dataset.hot;
  d.places[at].dataset.hot = "";
  d.at = at;
  navigator.vibrate?.(5);
  d.rows.forEach((row, i) => {
    if (i === d.from) return;
    const shift = i > d.from && i <= at ? -d.step : i < d.from && i >= at ? d.step : 0;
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
