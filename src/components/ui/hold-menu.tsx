"use client";

import { useId, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { useFloatingMenu } from "@/components/ui/use-floating-menu";
import { holdMenuClass, useHoldMenu } from "@/components/ui/use-hold-menu";
import { cn } from "@/lib/cn";

/** A row of a hold menu (a link, or a button that does something here). */
export const menuItemClass =
  "flex w-full items-center justify-between gap-3 rounded-lg px-3 py-1.5 text-left text-sm text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 disabled:opacity-(--faded)";
export const menuHeadingClass = "px-3 pt-2 pb-1 text-xs font-medium uppercase tracking-wide text-ink-faint";

const WIDTH = 260;

/**
 * The ⋯ button over a cover or a keepsake. With a pointer it's a disc that shows on hover. A
 * touch screen has no hover, so it always shows there, and as a small disc that leaves the art
 * alone; the tap area stays the same size.
 */
export const coverMenuButton =
  // `absolute!`: on touch screens globals.css makes every button relative.
  "absolute! z-10 grid size-8 place-items-center rounded-full text-white transition-opacity before:absolute before:rounded-full before:bg-black/55 before:backdrop-blur before:inset-0 [@media(hover:none)]:before:inset-[7px] [@media(hover:none)]:before:bg-black/45 [&>svg]:relative [@media(hover:none)]:[&>svg]:size-3";

/** The same button halfway down a row, on the card instead of on a picture: no disc behind it. */
const rowMenuButton = "absolute! top-1/2 right-0 z-10 grid size-8 -translate-y-1/2 place-items-center rounded-full text-ink hover:bg-surface-sunken";

/**
 * The menu behind a thing on the page (a book, a stack, a club's card, a friend): right-click
 * it, hold it on a touch screen, or use its ⋯ button. What the menu offers is up to the caller,
 * so everything that can be held opens, sits and closes the same way. The iPhone app's match is
 * a long press (`.contextMenu`, `.heldMenu`).
 */
export function HoldMenu({
  title,
  items,
  onOpen,
  busy,
  compact = false,
  row = false,
  className,
  children,
}: {
  /** What the menu is for: its heading, and the ⋯ button's name ("More for Dune"). */
  title: string;
  /**
   * The rows, each a `role="menuitem"` with `menuItemClass`. `close` puts the menu away;
   * `focusBack` gives the ⋯ button the keyboard's place again, after a pop-up a row opened.
   */
  items: (close: () => void, focusBack: () => void) => ReactNode;
  /** Each time it opens, before it shows: start any question it asks from the beginning. */
  onOpen?: () => void;
  /** Still finding out what to offer. */
  busy?: boolean;
  /**
   * Too small, or too full, for the ⋯ button (a spine, a row's thumbnail, a whole card): the
   * button shows only for the keyboard. Right-click and a long press still open the menu.
   */
  compact?: boolean;
  /**
   * A row of a list, not a cover: the ⋯ button ends where the row's divider ends and starts
   * level with the title, instead of sitting 6px inside a cover's corner. "middle" puts it
   * halfway down the row, always showing, where a list has its + and chevrons.
   */
  row?: boolean | "middle";
  className?: string;
  children: ReactNode;
}) {
  const { open, menu, button, layer, close, ...floating } = useFloatingMenu(WIDTH);
  const menuId = useId();
  const holdProps = useHoldMenu((x, y) => {
    onOpen?.();
    floating.openAt(x, y);
  });

  return (
    <div className={cn("group/menu relative", holdMenuClass, className)} {...holdProps}>
      {children}
      <button
        ref={button}
        type="button"
        data-menu-button
        onClick={() => {
          onOpen?.();
          floating.openUnderButton();
        }}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        title={`More for ${title}`}
        className={
          row === "middle"
            ? rowMenuButton
            : cn(
                coverMenuButton,
                compact
                  ? // Out of the pointer's way until the keyboard reaches it: unseen, it must not take a tap meant for the thing itself.
                    "pointer-events-none top-1.5 left-1/2 -translate-x-1/2 opacity-0 focus-visible:pointer-events-auto focus-visible:opacity-100"
                  : cn(
                      row ? "top-3 right-0" : "top-1.5 right-1.5",
                      "opacity-0 group-hover/menu:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-100",
                    ),
                // Open from a right-click or a hold, a small cover keeps it out of sight.
                open && !compact && "opacity-100",
              )
        }
      >
        <MoreDots />
        <span className="sr-only">More for {title}</span>
      </button>

      {open &&
        layer &&
        createPortal(
          <div
            ref={menu}
            id={menuId}
            role="menu"
            aria-label={title}
            aria-busy={busy}
            style={{ width: WIDTH }}
            className="glass fixed z-50 bg-surface-raised max-h-[calc(100dvh-16px)] overflow-y-auto rounded-2xl p-1.5 shadow-xl animate-pop-in"
          >
            <p className="truncate px-3 pt-1.5 pb-1 font-display text-base font-semibold text-ink">{title}</p>
            {items(close, floating.focusButton)}
          </div>,
          layer,
        )}
    </div>
  );
}

/** The line between groups of rows. */
export function MenuDivider() {
  return <div role="separator" className="my-1 border-t border-line" />;
}

export function MoreDots() {
  return (
    <svg aria-hidden viewBox="0 0 20 20" className="size-4" fill="currentColor">
      <circle cx="4" cy="10" r="1.7" />
      <circle cx="10" cy="10" r="1.7" />
      <circle cx="16" cy="10" r="1.7" />
    </svg>
  );
}
