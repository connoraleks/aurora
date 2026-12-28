"use client";

import { useEffect, useState, useSyncExternalStore, useTransition } from "react";
import { createPortal } from "react-dom";

/**
 * A line at the foot of the window about what just happened, with at most one thing to do about
 * it: "Moved to Want to read · Undo", "That didn't save. Try again." Call showNote() from
 * anywhere; NoteLayer (mounted once in the app layout) draws it, so it stays while you go to
 * another page. The iPhone app's is UndoToast (ios/Aurora/Shelf/BookMenu.swift).
 */
export interface Note {
  text: string;
  /** Something went wrong: read out right away. */
  problem?: boolean;
  act?: { label: string; run: () => Promise<unknown> };
}

type Shown = Note & { key: number };

let current: Shown | null = null;
let count = 0;
const listeners = new Set<() => void>();

function set(next: Shown | null) {
  current = next;
  listeners.forEach((tell) => tell());
}

export function showNote(note: Note) {
  set({ ...note, key: ++count });
}

function subscribe(tell: () => void) {
  listeners.add(tell);
  return () => void listeners.delete(tell);
}

const BARS = "foot-bars";

/** A bar along the foot of the window while something is going on (picking books, dragging one). Notes show above it. */
export function FootBar({ children }: { children: React.ReactNode }) {
  const place = useSyncExternalStore(noChange, () => document.getElementById(BARS), () => null);
  return place && createPortal(children, place);
}
const noChange = () => () => {};

/** Long enough to read, longer when there is something to press. */
const SHOWN_MS = 4000;
const SHOWN_WITH_ACT_MS = 7000;

export function NoteLayer() {
  const note = useSyncExternalStore(subscribe, () => current, () => null);
  const [held, setHeld] = useState(false);
  const [, start] = useTransition();

  useEffect(() => {
    if (!note || held) return;
    let timer: ReturnType<typeof setTimeout>;
    const wait = () => {
      timer = setTimeout(
        // A pop-up over the page (a new achievement) covers the note: it gets its time after that.
        () => (document.querySelector('[aria-modal="true"]') ? wait() : set(null)),
        note.act ? SHOWN_WITH_ACT_MS : SHOWN_MS,
      );
    };
    wait();
    return () => clearTimeout(timer);
  }, [note, held]);

  return (
    // On a phone it sits above the tab bar, not on it.
    <div className="pointer-events-none fixed inset-x-0 bottom-[calc(max(1rem,env(safe-area-inset-bottom))+4.75rem)] z-40 flex flex-col items-center gap-2 px-3 sm:bottom-4">
      {note && (
        <div
          key={note.key}
          data-note
          // Reading it, or on the way to its button with the mouse or the keyboard: it waits.
          onPointerEnter={(e) => e.pointerType === "mouse" && setHeld(true)}
          onPointerLeave={() => setHeld(false)}
          onFocus={() => setHeld(true)}
          onBlur={() => setHeld(false)}
          className="glass pointer-events-auto flex animate-settle-in items-center gap-3 rounded-3xl bg-surface-raised px-4 py-2 text-sm font-medium text-ink shadow-lg"
        >
          <p role={note.problem ? "alert" : "status"}>{note.text}</p>
          {note.act && (
            <button
              type="button"
              className="shrink-0 font-semibold text-accent"
              onClick={() => {
                const { run } = note.act!;
                setHeld(false);
                set(null);
                start(async () => void (await run()));
              }}
            >
              {note.act.label}
            </button>
          )}
        </div>
      )}
      <div id={BARS} className="flex w-full flex-col items-center gap-2 empty:hidden" />
    </div>
  );
}
