"use client";

import { useEffect, useRef } from "react";

/**
 * Sits in the Activity card. When a cheer notification or Home's cheers line leads here
 * (/friends#activity), scrolls to the newest cheer row, opening "Show more" if it's folded in
 * there, and lights it for a moment, so you see who cheered rather than the top of the card.
 * Same as the iPhone app (CheerHistory.focus).
 */
export function CheerFocus() {
  const ref = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    function focus() {
      if (window.location.hash !== "#activity") return;
      const row = ref.current?.closest("#activity")?.querySelector<HTMLElement>("[data-cheer-row]");
      if (!row) return;
      const fold = row.closest("details");
      if (fold && !fold.open) fold.open = true;
      const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      row.scrollIntoView({ block: "center", behavior: still ? "auto" : "smooth" });
      row.dataset.lit = "true";
      clearTimeout(timer);
      timer = setTimeout(() => delete row.dataset.lit, 2500);
    }
    focus();
    window.addEventListener("hashchange", focus);
    return () => {
      clearTimeout(timer);
      window.removeEventListener("hashchange", focus);
    };
  }, []);
  return <span ref={ref} hidden />;
}
