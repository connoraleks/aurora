"use client";

import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";
import { themeRoot } from "./theme-root";
import { useMenuKeys } from "./use-menu-keys";

/**
 * A menu floating over the page where you right-clicked, or under its ⋯ button: kept on
 * screen, with the arrow keys moving between its items. It closes on Escape (focus goes back
 * to the button), a click outside, scrolling the page or resizing the window.
 *
 * Draw it with a portal on `layer`, not where it opens from: a frosted card (`glass`) holds a
 * `position: fixed` menu to its own corner, and the next card paints over it.
 */
export function useFloatingMenu(width: number) {
  const [at, setAt] = useState<{ x: number; y: number } | null>(null);
  const [layer, setLayer] = useState<HTMLElement | null>(null);
  const menu = useRef<HTMLDivElement>(null);
  const button = useRef<HTMLButtonElement>(null);
  const open = at !== null;
  useMenuKeys(menu, open);
  const close = useCallback(() => setAt(null), []);
  const openAt = (x: number, y: number) => {
    setLayer(themeRoot(button.current));
    setAt({ x, y });
  };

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
    /** Where the menu is drawn: over the page, on the themed layer it opened from. */
    layer,
    close,
    /** The keyboard's place goes back to the ⋯ button, once a pop-up a row opened has closed. */
    focusButton: () => button.current?.focus(),
    openAt,
    openUnderButton: () => {
      const r = button.current?.getBoundingClientRect();
      if (r) openAt(r.right - width, r.bottom + 6);
    },
  };
}
