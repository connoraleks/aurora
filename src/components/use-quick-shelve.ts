"use client";

import { useState, useTransition } from "react";
import { quickShelveAction } from "@/app/(app)/books/menu-actions";

const LISTS = { want_to_read: "Want to read", reading: "Reading now" } as const;

/**
 * Putting a book in your library from a menu: does it, says how it went, then puts the menu
 * away. Shared by every menu that offers it, so they all say the same thing.
 */
export function useQuickShelve(bookId: string) {
  const [result, setResult] = useState<string | null>(null);
  const [adding, startAdding] = useTransition();
  return {
    /** Asked already: nothing to press twice. */
    busy: adding || result != null,
    /** What to say under the choices. Null until one is picked. */
    status: result ?? (adding ? "Adding…" : null),
    reset: () => setResult(null),
    add(list: keyof typeof LISTS, close: () => void) {
      startAdding(async () => {
        const { ok } = await quickShelveAction(bookId, list);
        setResult(ok ? `Added to ${LISTS[list]}` : "Couldn't add it. Try again.");
        if (ok) window.setTimeout(close, 900);
      });
    },
  };
}
