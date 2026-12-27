"use client";

import Link from "next/link";
import { useEffect, useId, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { KEEPSAKE_INFO, KEEPSAKE_WIDTH, keepsakeGoal, keepsakeHeight, keepsakeStampName, type Keepsake, type ShelfLook } from "@/domain/shelf-look";
import { cn } from "@/lib/cn";
import { MoreDots, coverMenuButton, menuHeadingClass, menuItemClass } from "./ui/hold-menu";
import { useKeepsakeChanges, useKeepsakeDrag } from "./keepsake-dnd";
import { KeepsakeMark, ShelfSample } from "./shelf-look";
import { useDialogFocus } from "./ui/use-dialog-focus";
import { useFloatingMenu } from "./ui/use-floating-menu";

/** A shelf (bookcase section) a keepsake can stand on. */
export interface KeepsakeShelf {
  key: string;
  title: string;
}

/**
 * A keepsake standing among the books of a cover grid, the size of a small book, or on a
 * shelf of spines. Tap it to see it up close: its name and the stamp it came with. On your
 * own bookcase it can be dragged to another place (keepsake-dnd.tsx), and it has a menu like a
 * book's (right-click, or its ⋯ button): move it to a shelf, put it away. Matches the iPhone
 * app's KeepsakeSheet and KeepsakeMenu.
 */
export function KeepsakeButton({
  keepsake,
  look,
  standsOn,
  chosen,
  shelves,
  spines = false,
}: {
  keepsake: Keepsake;
  /** The shelf style and its back, for the card's own bit of shelf. */
  look: Pick<ShelfLook, "shelf" | "back">;
  /** The key of the section it stands in now. */
  standsOn: string;
  /** The section it was moved to, if any (and if that section shows here). */
  chosen: string | null;
  /** The sections of this bookcase it could stand on, in order. */
  shelves: KeepsakeShelf[];
  /** Standing among spines: it fills the width it is given and answers taps the row's whole height. */
  spines?: boolean;
}) {
  const [looking, setLooking] = useState(false);
  const opener = useRef<HTMLDivElement>(null);
  const drag = useKeepsakeDrag(keepsake, standsOn);
  const changes = useKeepsakeChanges();
  const { open, menu, button, layer, close, openAt, openUnderButton } = useFloatingMenu(MENU_WIDTH);
  const menuId = useId();
  const { name } = KEEPSAKE_INFO[keepsake];

  const choices: { shelf: KeepsakeShelf | null; title: string; detail?: string }[] = [
    { shelf: null, title: "Automatic", detail: chosen == null ? `Now on ${shelves.find((s) => s.key === standsOn)?.title ?? "a shelf"}` : "Finds a shelf by itself" },
    ...shelves.map((s) => ({ shelf: s, title: s.title })),
  ];

  return (
    <>
      {/* Not a <button>: Firefox doesn't start a drag from one. */}
      <div
        ref={opener}
        {...drag.props}
        role="button"
        tabIndex={0}
        aria-haspopup="dialog"
        aria-label={`${name}, a keepsake from the ${keepsakeStampName(keepsake)} stamp`}
        onClick={() => setLooking(true)}
        onKeyDown={(e) => {
          if (e.key !== "Enter" && e.key !== " ") return;
          e.preventDefault();
          setLooking(true);
        }}
        onContextMenu={
          changes
            ? (e) => {
                e.preventDefault();
                openAt(e.clientX, e.clientY);
              }
            : undefined
        }
        className={cn(
          "peer relative block w-full cursor-pointer overflow-visible rounded-lg transition-[filter,opacity] select-none hover:brightness-110 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-focus",
          spines ? "h-full" : "shelf-stand aspect-[2/3]",
          drag.faded && "opacity-40",
        )}
      >
        <KeepsakeMark keepsake={keepsake} className={cn("absolute bottom-0", spines ? "inset-x-0 w-full" : "inset-x-[9%] w-[82%]")} />
        {!spines && <span aria-hidden className="shelf-shadow absolute inset-x-[16%] -bottom-1.5 h-3 rounded-full bg-black/35 blur-md" />}
      </div>
      {changes && (
        <button
          ref={button}
          type="button"
          onClick={openUnderButton}
          aria-haspopup="menu"
          aria-expanded={open}
          aria-controls={open ? menuId : undefined}
          title={`More for ${name}`}
          // Just above the drawing, however tall it is (percentages here are of the tile's width). Among
          // covers it's measured up from the end of the space above, wherever that is: it has no `top`.
          style={
            spines
              ? { marginBottom: `calc(${keepsakeHeight(keepsake) * 100}% + 0.25rem)` }
              : { marginTop: `calc(${keepsakeHeight(keepsake) * KEEPSAKE_WIDTH * -100}% - 2.25rem)` }
          }
          className={cn(
            coverMenuButton,
            "opacity-0 peer-hover:opacity-100 hover:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-100",
            // Between spines its touch area grows to the right, like the keepsake's own.
            spines ? "bottom-0 left-[max(0px,calc(50%-1rem))] after:-right-3 after:left-0" : "left-[calc(50%-1rem)]",
            open && "opacity-100",
          )}
        >
          <MoreDots />
          <span className="sr-only">More for {name}</span>
        </button>
      )}
      {changes && open &&
        layer &&
        createPortal(
          <div
            ref={menu}
            id={menuId}
            role="menu"
            aria-label={name}
            style={{ width: MENU_WIDTH }}
            className="glass fixed z-50 flex bg-surface-raised max-h-[calc(100dvh-16px)] flex-col overflow-y-auto rounded-2xl p-1.5 shadow-xl animate-pop-in"
          >
            <p className="truncate px-3 pt-1.5 pb-1 font-display text-base font-semibold text-ink">{name}</p>
            <p id={`${menuId}-move`} className={menuHeadingClass}>
              Move to
            </p>
            {/* A bookcase by series or author has many shelves: they scroll, so what's under them stays in reach. */}
            <div role="group" aria-labelledby={`${menuId}-move`} className="max-h-[min(20rem,45dvh)] flex-none overflow-y-auto">
              {choices.map((c) => {
                const on = (c.shelf?.key ?? null) === chosen;
                return (
                  <button
                    key={c.shelf?.key ?? "auto"}
                    type="button"
                    role="menuitemradio"
                    aria-checked={on}
                    onClick={() => {
                      close();
                      if (!on) changes.move(keepsake, c.shelf);
                    }}
                    className={menuItemClass}
                  >
                    <span className="flex min-w-0 flex-col">
                      <span className="truncate">{c.title}</span>
                      {c.detail && <span className="truncate text-xs text-ink-faint">{c.detail}</span>}
                    </span>
                    {on && <span aria-hidden>✓</span>}
                  </button>
                );
              })}
            </div>
            <div className="my-1 border-t border-line" />
            <button
              role="menuitem"
              type="button"
              onClick={() => {
                close();
                changes.putAway(keepsake);
              }}
              className={menuItemClass}
            >
              Put away
            </button>
            <Link role="menuitem" href="/profile/customize/bookcase" className={menuItemClass}>
              Bookcase look
            </Link>
          </div>,
          layer,
        )}
      {looking && (
        <KeepsakeCard
          keepsake={keepsake}
          look={look}
          onClose={() => {
            setLooking(false);
            opener.current?.focus();
          }}
        />
      )}
    </>
  );
}

const MENU_WIDTH = 260;

/** A keepsake up close: what it is and how it was earned. */
function KeepsakeCard({ keepsake, look, onClose }: { keepsake: Keepsake; look: Pick<ShelfLook, "shelf" | "back">; onClose: () => void }) {
  const dialog = useRef<HTMLDivElement>(null);
  useDialogFocus(dialog, true);

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => event.key === "Escape" && onClose();
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [onClose]);

  return (
    <div
      className="fixed inset-0 z-40 flex animate-fade-in items-end justify-center bg-bg/70 backdrop-blur-sm sm:items-center sm:p-6"
      onClick={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <div
        ref={dialog}
        role="dialog"
        aria-modal="true"
        aria-labelledby="keepsake-title"
        tabIndex={-1}
        data-autofocus
        className="glass keepsake-sheet flex max-h-[92dvh] w-full max-w-md animate-rise-in flex-col rounded-t-3xl px-5 pt-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] shadow-[var(--shadow-md)] sm:rounded-3xl sm:px-7 sm:pt-6 sm:pb-6"
      >
        <div className="flex justify-end">
          <button
            type="button"
            onClick={onClose}
            aria-label="Close"
            className="flex size-11 flex-none items-center justify-center rounded-full bg-surface-sunken text-ink hover:bg-surface-raised"
          >
            <svg aria-hidden viewBox="0 0 16 16" className="size-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
              <path d="M4 4l8 8M12 4l-8 8" />
            </svg>
          </button>
        </div>
        <div className="-mt-6 flex flex-col items-center gap-1 text-center">
          <div className="relative">
            <span aria-hidden className="keepsake-glow" />
            <ShelfSample shelf={look.shelf} className="w-44 px-6 pt-4">
              <KeepsakeMark keepsake={keepsake} className="w-24" />
            </ShelfSample>
          </div>
          <h2 id="keepsake-title" className="mt-3 font-display text-2xl font-semibold text-ink">
            {KEEPSAKE_INFO[keepsake].name}
          </h2>
          <p className="text-sm text-ink">
            A keepsake from the <span className="font-semibold text-accent">{keepsakeStampName(keepsake)}</span> stamp
          </p>
          <p className="text-sm text-ink-muted">Earned by: {keepsakeGoal(keepsake).toLowerCase()}</p>
        </div>
      </div>
    </div>
  );
}
