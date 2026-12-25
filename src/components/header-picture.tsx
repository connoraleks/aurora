"use client";

import { useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/cn";

export const PANEL = "header-picture-panel";

/**
 * A button among a profile's other buttons that makes a picture (the library card, a reading
 * match). The picture opens in `HeaderPictureSlot`, under the header, where it has the page's
 * width instead of squeezing the name beside it. `children` draws the panel, given what closes it. A `className` replaces
 * the pill's look, for a button that is part of something else (your page's slim row).
 */
export function HeaderPictureButton({ label, className, children }: { label: ReactNode; className?: string; children: (close: () => void) => ReactNode }) {
  const [slot, setSlot] = useState<HTMLElement | null>(null);
  const button = {
    type: "button",
    onClick: () => setSlot(slot ? null : document.getElementById(PANEL)),
    "aria-expanded": slot != null,
    "aria-controls": PANEL,
  } as const;
  return (
    <>
      {className ? (
        <button {...button} className={className}>
          {label}
        </button>
      ) : (
        <Button {...button} variant="secondary">
          {label}
        </Button>
      )}
      {slot && createPortal(children(() => setSlot(null)), slot)}
    </>
  );
}

/**
 * Where the picture opens, and the form that reports someone (`PersonMenu`). Empty until then.
 * `underActions`: on a phone the row of buttons (`ProfileActionRow`) hangs over the card's padding, so the panel starts that much further down.
 */
export function HeaderPictureSlot({ underActions = false }: { underActions?: boolean }) {
  return <div id={PANEL} className={cn("empty:hidden", underActions ? "mt-[calc(var(--spacing-card)*2)] sm:mt-4" : "mt-4")} />;
}
