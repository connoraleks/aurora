"use client";

import { useEffect, useId, useRef, useState } from "react";
import { cn } from "@/lib/cn";

/**
 * A button that opens a small panel under it: the book page's ••• menu and its status
 * chip. The panel's contents are server-rendered forms passed as children. Closes on
 * Escape, a click outside, or (for menus of one-tap actions) after a form inside submits.
 */
export function Popover({
  label,
  ariaLabel,
  buttonClassName,
  align = "right",
  closeOnSubmit = true,
  children,
}: {
  label: React.ReactNode;
  ariaLabel?: string;
  buttonClassName?: string;
  align?: "left" | "right";
  closeOnSubmit?: boolean;
  children: React.ReactNode;
}) {
  const [open, setOpen] = useState(false);
  const root = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const panelId = useId();

  useEffect(() => {
    if (!open) return;
    function onPointer(event: PointerEvent) {
      if (!root.current?.contains(event.target as Node)) setOpen(false);
    }
    function onKey(event: KeyboardEvent) {
      if (event.key === "Escape") {
        setOpen(false);
        button.current?.focus();
      }
    }
    document.addEventListener("pointerdown", onPointer);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("pointerdown", onPointer);
      document.removeEventListener("keydown", onKey);
    };
  }, [open]);

  return (
    <div ref={root} className="relative">
      <button
        ref={button}
        type="button"
        aria-haspopup="true"
        aria-expanded={open}
        aria-controls={open ? panelId : undefined}
        aria-label={ariaLabel}
        onClick={() => setOpen((v) => !v)}
        className={buttonClassName}
      >
        {label}
      </button>
      {open && (
        <div
          id={panelId}
          onSubmit={closeOnSubmit ? () => setTimeout(() => setOpen(false), 400) : undefined}
          className={cn(
            "glass absolute top-full z-40 mt-2 flex max-h-[70dvh] w-[272px] flex-col gap-0.5 overflow-y-auto rounded-2xl bg-surface-raised p-1.5 shadow-xl",
            align === "right" ? "right-0" : "left-0",
          )}
        >
          {children}
        </div>
      )}
    </div>
  );
}
