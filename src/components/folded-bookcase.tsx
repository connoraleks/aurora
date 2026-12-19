"use client";

import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/cn";

/** How much of a folded bookcase shows: its tools, a shelf title and about two rows of covers. */
const FOLDED_HEIGHT = 660;

/**
 * A profile's bookcase, cut to its first rows with a "See all" button when panels follow it.
 * The whole bookcase ran four screens on a phone, with quotes and the guestbook under it. It
 * opens for good once asked, when a link points into it, or when the keyboard walks into the
 * hidden part. A bookcase that already fits is left alone.
 */
export function FoldedBookcase({ fold, label, children }: { fold: boolean; label: string; children: React.ReactNode }) {
  const [open, setOpen] = useState(!fold);
  const [fits, setFits] = useState(false);
  const box = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const inner = box.current?.firstElementChild;
    if (!inner) return;
    // Opening it for a few more pixels would be silly: leave room for most of another row.
    const measure = () => setFits(inner.scrollHeight <= FOLDED_HEIGHT + 200);
    measure();
    const watch = new ResizeObserver(measure);
    watch.observe(inner);
    const fromLink = () => {
      if (window.location.hash.startsWith("#bookcase")) setOpen(true);
    };
    fromLink();
    window.addEventListener("hashchange", fromLink);
    return () => {
      watch.disconnect();
      window.removeEventListener("hashchange", fromLink);
    };
  }, []);

  const folded = !open && !fits;
  return (
    <div className="flex flex-col gap-3">
      <div
        ref={box}
        style={folded ? { maxHeight: FOLDED_HEIGHT } : undefined}
        className={cn(folded && "overflow-hidden [mask-image:linear-gradient(to_bottom,black_calc(100%-96px),transparent)]")}
        onFocusCapture={(event) => {
          const edge = box.current?.getBoundingClientRect().bottom ?? Infinity;
          if (folded && (event.target as HTMLElement).getBoundingClientRect().bottom > edge - 48) setOpen(true);
        }}
      >
        <div>{children}</div>
      </div>
      {folded && (
        <div className="flex justify-center">
          <Button type="button" variant="secondary" onClick={() => setOpen(true)}>
            {label}
          </Button>
        </div>
      )}
    </div>
  );
}
