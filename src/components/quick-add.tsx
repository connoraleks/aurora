"use client";

import { useTransition } from "react";
import { quickShelveAction } from "@/app/(app)/books/menu-actions";
import { showNote } from "@/components/ui/note";

/**
 * "+ Add" on a book of a series you don't have yet: it goes on Want to read at once. The rest of
 * the slot opens the book's page, and its menu can start it instead.
 */
export function QuickAdd({ bookId, title, className }: { bookId: string; title: string; className?: string }) {
  const [adding, start] = useTransition();
  return (
    <button
      type="button"
      disabled={adding}
      aria-label={`+ Add ${title}`}
      onClick={() =>
        start(async () => {
          const { ok } = await quickShelveAction(bookId, "want_to_read").catch(() => ({ ok: false }));
          showNote(ok ? { text: "Added to Want to read" } : { text: "Couldn't add it. Try again.", problem: true });
        })
      }
      className={className}
    >
      {adding ? "Adding…" : "+ Add"}
    </button>
  );
}
