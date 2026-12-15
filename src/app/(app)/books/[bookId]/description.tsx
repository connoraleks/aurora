"use client";

import { useState } from "react";
import { cn } from "@/lib/cn";

/**
 * The book's description, four lines until "Read more". Short ones show whole, no button.
 * `credit` (where the text came from) sits at the end of the same line as the button.
 */
export function Description({ text, credit }: { text: string; credit?: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  const long = text.length > 260 || text.split("\n").length > 4;
  return (
    <div className="flex flex-col gap-2">
      <p className={cn("text-sm leading-relaxed whitespace-pre-line text-ink-muted", long && !open && "line-clamp-4")}>{text}</p>
      {(long || credit) && (
        <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
          {long && (
            <button
              type="button"
              aria-expanded={open}
              onClick={() => setOpen((v) => !v)}
              className="relative text-sm font-semibold text-accent after:absolute after:-inset-2 after:content-[''] hover:text-accent-hover"
            >
              {open ? "Show less" : "Read more"}
            </button>
          )}
          {credit && <span className="ml-auto">{credit}</span>}
        </div>
      )}
    </div>
  );
}
