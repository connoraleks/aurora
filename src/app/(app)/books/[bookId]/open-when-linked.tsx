"use client";

import { useEffect, useRef } from "react";

/**
 * Sits inside a folded `<details id>` and opens it when the address points at it (#quotes
 * from the friends feed, #readers from the rating in the header), since a closed row would
 * leave the reader looking at nothing.
 */
export function OpenWhenLinked({ id }: { id: string }) {
  const ref = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    function open() {
      if (window.location.hash !== `#${id}`) return;
      const fold = ref.current?.closest("details");
      if (!fold || fold.open) return;
      fold.open = true;
      fold.scrollIntoView({ block: "start" });
    }
    open();
    window.addEventListener("hashchange", open);
    return () => window.removeEventListener("hashchange", open);
  }, [id]);
  return <span ref={ref} hidden />;
}
