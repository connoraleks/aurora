"use client";

import { useEffect, useRef, type ReactNode } from "react";
import { cn } from "@/lib/cn";
import { Cross } from "./menu-icons";
import { useDialogFocus } from "./use-dialog-focus";

/**
 * A pop-up over the whole page: up from the bottom edge on a phone, centered on a wider screen.
 * Escape and a click beside it close it, and the keyboard's focus stays inside. Render it only
 * while it's open.
 */
export function Dialog({
  titleId,
  onClose,
  className,
  children,
}: {
  /** The id of the heading that names it. */
  titleId: string;
  onClose: () => void;
  /** Its width and padding. */
  className?: string;
  children: ReactNode;
}) {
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
        aria-labelledby={titleId}
        // Focus lands on the pop-up itself, so a screen reader starts at its title.
        tabIndex={-1}
        data-autofocus
        className={cn(
          "glass flex max-h-[92dvh] w-full animate-rise-in flex-col rounded-t-3xl px-5 pb-[max(1.25rem,env(safe-area-inset-bottom))] shadow-[var(--shadow-md)] sm:rounded-3xl",
          className,
        )}
      >
        {children}
      </div>
    </div>
  );
}

/** The round ✕ at the top of a Dialog. */
export function DialogClose({ onClick }: { onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label="Close"
      className="flex size-11 flex-none items-center justify-center rounded-full bg-surface-sunken text-ink hover:bg-surface-raised"
    >
      <Cross />
    </button>
  );
}
