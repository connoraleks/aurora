"use client";

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { useMenuKeys } from "./use-menu-keys";

/**
 * A menu floating over the page where you right-clicked, or under its ⋯ button: kept on
 * screen, with the arrow keys moving between its items. It closes on Escape (focus goes back
 * to the button), a click outside, scrolling the page or resizing the window.
 */
export function useFloatingMenu(width: number) {
  const [at, setAt] = useState<{ x: number; y: number } | null>(null);
  const menu = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const open = at !== null;
  useMenuKeys(menu, open);
  const close = useCallback(() => setAt(null), []);

  // Measured once it's drawn, then moved so all of it is on screen. Again whenever it grows:
  // a book's menu fills in after it opens, and "Remove" or "Unstack all" ask first in place.
  useLayoutEffect(() => {
    const el = menu.current;
    if (!at || !el) return;
    const place = () => {
      // On a phone the tab bar floats over the bottom of the page: the menu stays above it.
      const bar = document.querySelector("[data-tab-bar]")?.getBoundingClientRect();
      const floor = bar?.height ? bar.top : window.innerHeight;
      el.style.maxHeight = `${floor - 16}px`;
      el.style.left = `${Math.max(8, Math.min(at.x, window.innerWidth - width - 8))}px`;
      el.style.top = `${Math.max(8, Math.min(at.y, floor - el.offsetHeight - 8))}px`;
    };
    place();
    const watch = new ResizeObserver(place);
    watch.observe(el);
    return () => watch.disconnect();
  }, [at, width]);

  useEffect(() => {
    if (!open) return;
    function onPointer(event: PointerEvent) {
      if (!menu.current?.contains(event.target as Node)) close();
    }
    function onKey(event: KeyboardEvent) {
      if (event.key === "Escape") {
        close();
        button.current?.focus();
      }
    }
    document.addEventListener("pointerdown", onPointer);
    document.addEventListener("keydown", onKey);
    window.addEventListener("scroll", close, { passive: true });
    window.addEventListener("resize", close);
    return () => {
      document.removeEventListener("pointerdown", onPointer);
      document.removeEventListener("keydown", onKey);
      window.removeEventListener("scroll", close);
      window.removeEventListener("resize", close);
    };
  }, [open, close]);

  return {
    open,
    menu,
    button,
    close,
    openAt: (x: number, y: number) => setAt({ x, y }),
    openUnderButton: () => {
      const r = button.current?.getBoundingClientRect();
      if (r) setAt({ x: r.right - width, y: r.bottom + 6 });
    },
  };
}
