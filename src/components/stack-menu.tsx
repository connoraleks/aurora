"use client";

import Link from "next/link";
import { useState } from "react";
import { deleteStackAction } from "@/app/(app)/shelf/actions";
import { HoldMenu, MenuDivider, menuItemClass } from "@/components/ui/hold-menu";
import { PendingButton } from "@/components/ui/pending-button";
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

  return (
    <HoldMenu
      title={name}
      onOpen={() => setConfirming(false)}
      compact={compact}
      items={(close) => (
        <>
          <Link role="menuitem" href={`${href}#stack-name`} onClick={close} className={menuItemClass}>
            Rename…
          </Link>
          <MenuDivider />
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
        </>
      )}
    >
      {children}
    </HoldMenu>
  );
}
