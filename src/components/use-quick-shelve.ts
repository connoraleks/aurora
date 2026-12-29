"use client";

import { useState, useTransition } from "react";
import { quickShelveAction } from "@/app/(app)/books/menu-actions";
import { addCandidateToShelfAction } from "@/app/(app)/shelf/actions";

const LISTS = { want_to_read: "Want to read", reading: "Reading now", finished: "Read" } as const;
export type QuickList = keyof typeof LISTS;

const FAILED = "Couldn't add it. Try again.";

/**
 * Putting a book in your library from a menu: does it, says how it went, then puts the menu
 * away. Shared by every menu that offers it, so they all say the same thing.
 */
export function useQuickShelve(bookId: string | null, onAdded?: (bookId: string, list: QuickList) => void) {
  const [result, setResult] = useState<string | null>(null);
  const [adding, startAdding] = useTransition();
  return {
    /** Asked already: nothing to press twice. (After a failure the menu is opened again.) */
    busy: adding || result != null,
    /** What to say under the choices. Null until one is picked. */
    status: result ?? (adding ? "Adding…" : null),
    reset: () => setResult(null),
    add(list: QuickList, close: () => void) {
      if (!bookId) return;
      startAdding(async () => {
        const { ok } = await quickShelveAction(bookId, list).catch(() => ({ ok: false }));
        setResult(ok ? `Added to ${LISTS[list]}` : FAILED);
        if (!ok) return;
        onAdded?.(bookId, list);
        window.setTimeout(close, 900);
      });
    },
    /** Onto one of your shelves, and Want to read with it. */
    addToShelf(shelf: { id: string; name: string }, close: () => void) {
      if (!bookId) return;
      startAdding(async () => {
        const fd = new FormData();
        fd.set("shelfId", shelf.id);
        fd.set("bookId", bookId);
        const { entryId } = await addCandidateToShelfAction(fd).catch(() => ({ entryId: null }));
        setResult(entryId ? `Added to ${shelf.name}` : FAILED);
        if (!entryId) return;
        onAdded?.(bookId, "want_to_read");
        window.setTimeout(close, 900);
      });
    },
  };
}
