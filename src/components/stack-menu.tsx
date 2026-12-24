"use client";

import Link from "next/link";
import { useId, useState } from "react";
import { deleteStackAction } from "@/app/(app)/shelf/actions";
import { menuItemClass, MoreDots } from "@/components/book-menu";
import { PendingButton } from "@/components/ui/pending-button";
import { useFloatingMenu } from "@/components/ui/use-floating-menu";
import { holdMenuClass, useHoldMenu } from "@/components/ui/use-hold-menu";
import { cn } from "@/lib/cn";

/**
 * The menu behind one of your stacks in the Library, opened the way a book's is (right-click,
 * a long press, or its ⋯ button): rename it, or take its books out. A tap still opens it. Mirrors the
 * iPhone app (StackMenu in ios/Aurora/Shelf/StackMenu.swift).
 */
export function StackMenu({
  id,
  name,
  count,
  href,
  compact = false,
  children,
}: {
  id: string;
  name: string;
  count: number;
  /** The stack's own page. */
  href: string;
  /** A row or a run of spines: no ⋯ button to see, as for a book there. */
  compact?: boolean;
  children: React.ReactNode;
}) {
  const [confirming, setConfirming] = useState(false);
  const { open, menu, button, close, ...floating } = useFloatingMenu(260);
  const menuId = useId();
  const holdProps = useHoldMenu((x, y) => {
    setConfirming(false);
    floating.openAt(x, y);
  });

  return (
    <div className={cn("group/menu relative", holdMenuClass)} {...holdProps}>
      {children}
      <button
        ref={button}
        type="button"
        data-menu-button
        onClick={() => {
          setConfirming(false);
          floating.openUnderButton();
        }}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? menuId : undefined}
        title={`More for ${name}`}
        className={cn(
          // `absolute!`: on touch screens globals.css makes every button relative.
          "absolute! z-10 grid size-8 place-items-center rounded-full bg-black/55 text-white backdrop-blur transition-opacity",
          compact
            ? "pointer-events-none top-1.5 left-1/2 -translate-x-1/2 opacity-0 focus-visible:pointer-events-auto focus-visible:opacity-100"
            : "top-1.5 right-1.5 opacity-0 group-hover/menu:opacity-100 focus-visible:opacity-100 [@media(hover:none)]:opacity-100",
          // Open from a right-click or a hold, a small cover keeps it out of sight.
          open && !compact && "opacity-100",
        )}
      >
        <MoreDots />
        <span className="sr-only">More for {name}</span>
      </button>
      {open && (
        <div
          ref={menu}
          id={menuId}
          role="menu"
          aria-label={name}
          className="glass fixed z-50 bg-surface-raised max-h-[calc(100dvh-16px)] w-[260px] overflow-y-auto rounded-2xl p-1.5 shadow-xl animate-pop-in"
        >
          <p className="truncate px-3 pt-1.5 pb-1 font-display text-base font-semibold text-ink">{name}</p>
          <Link role="menuitem" href={`${href}#stack-name`} onClick={close} className={menuItemClass}>
            Rename…
          </Link>
          <div className="my-1 border-t border-line" />
          {confirming ? (
            <form action={deleteStackAction} className="flex flex-col gap-2 px-3 py-1.5">
              <input type="hidden" name="stackId" value={id} />
              <span className="text-sm text-ink-muted">
                Take all {count} out? Every book stays in your library.
              </span>
              <PendingButton role="menuitem" type="submit" className="self-start rounded-full bg-danger px-3 py-1 text-sm font-medium text-white">
                Unstack all
              </PendingButton>
            </form>
          ) : (
            <button role="menuitem" type="button" onClick={() => setConfirming(true)} className={cn(menuItemClass, "text-danger")}>
              Unstack all
            </button>
          )}
        </div>
      )}
    </div>
  );
}
