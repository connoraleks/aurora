"use client";

import { useState, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { Button } from "@/components/ui/button";

const PANEL = "header-picture-panel";

/**
 * A button among a profile's other buttons that makes a picture (the library card, a reading
 * match). The picture opens in `HeaderPictureSlot`, under the header, where it has the page's
 * width instead of squeezing the name beside it. `children` draws the panel, given what closes it.
 */
export function HeaderPictureButton({ label, size = "sm", children }: { label: string; size?: "sm" | "md"; children: (close: () => void) => ReactNode }) {
  const [slot, setSlot] = useState<HTMLElement | null>(null);
  return (
    <>
      <Button size={size} variant="secondary" onClick={() => setSlot(slot ? null : document.getElementById(PANEL))} aria-expanded={slot != null} aria-controls={PANEL}>
        {label}
      </Button>
      {slot && createPortal(children(() => setSlot(null)), slot)}
    </>
  );
}

/** Where the picture opens. Empty until then. */
export function HeaderPictureSlot() {
  return <div id={PANEL} className="mt-4 empty:hidden" />;
}
