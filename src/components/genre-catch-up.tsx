"use client";

import { useEffect, useRef, useState } from "react";
import { fillGenresAction } from "@/app/(app)/shelf/actions";

/**
 * Under the toolbar of your Library arranged by genre. Books the catalog was never asked
 * about get looked up a few at a time (the shelves fill in as answers arrive); after that,
 * a line on how to shelve the books that still have no genre.
 */
export function GenreCatchUp({ waiting, unknown }: { waiting: number; unknown: number }) {
  const [left, setLeft] = useState(waiting);
  const [looking, setLooking] = useState(waiting > 0);
  const started = useRef(false);

  useEffect(() => {
    if (waiting === 0 || started.current) return;
    started.current = true;
    void (async () => {
      // Each call looks a handful up; stop when a call gets nowhere (the catalog is unreachable).
      for (let round = 0; round < 60; round++) {
        let result: { checked: number; remaining: number };
        try {
          result = await fillGenresAction();
        } catch {
          break;
        }
        setLeft(result.remaining);
        if (result.remaining === 0 || result.checked === 0) break;
      }
      setLooking(false);
    })();
  }, [waiting]);

  if (looking) {
    return (
      <p className="text-sm text-ink-muted" role="status">
        Finding genres for {left === 1 ? "1 book" : `${left} books`}… Shelves fill in as they&apos;re found.
      </p>
    );
  }
  if (unknown === 0) return null;
  return (
    <p className="text-sm text-ink-muted">
      {left > 0 ? "The catalog couldn't be reached for some books; they'll get a genre later. " : ""}
      To shelve a book yourself, open it and choose ⋯ then Genre.
    </p>
  );
}
