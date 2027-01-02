"use client";

import { useEffect, type RefObject } from "react";

const ITEMS = '[role="menuitem"], [role="menuitemradio"], [role="menuitemcheckbox"]';

/** The menu's items that can take focus now, top to bottom. */
export function menuItems(menu: HTMLElement): HTMLElement[] {
  return [...menu.querySelectorAll<HTMLElement>(ITEMS)].filter(
    (el) => !el.matches(":disabled, [aria-disabled='true']") && el.getClientRects().length > 0,
  );
}

/** Where focus goes from `index` for a key, in a list of `count` items; null for other keys. */
export function nextMenuIndex(key: string, index: number, count: number): number | null {
  if (count === 0) return null;
  switch (key) {
    case "ArrowDown":
      return index < 0 ? 0 : (index + 1) % count;
    case "ArrowUp":
      return index < 0 ? count - 1 : (index - 1 + count) % count;
    case "Home":
      return 0;
    case "End":
      return count - 1;
    default:
      return null;
  }
}

/**
 * Keyboard for a `role="menu"` panel, as screen reader users expect from a menu: focus
 * starts on the first item when it opens, the up and down arrows move between items (and
 * wrap), Home and End jump to the ends. Tab and Escape keep working as before. The items
 * are the elements with a menuitem role; headings and dividers in between are skipped.
 */
export function useMenuKeys(menu: RefObject<HTMLElement | null>, open: boolean) {
  useEffect(() => {
    const el = menu.current;
    if (!open || !el) return;
    if (!el.contains(document.activeElement)) menuItems(el)[0]?.focus();
    function onKey(event: KeyboardEvent) {
      if (!el || event.altKey || event.ctrlKey || event.metaKey) return;
      // In a search box over the items, Home and End move the cursor.
      if (event.target instanceof HTMLInputElement && (event.key === "Home" || event.key === "End")) return;
      const items = menuItems(el);
      const next = nextMenuIndex(event.key, items.indexOf(document.activeElement as HTMLElement), items.length);
      if (next === null) return;
      event.preventDefault();
      items[next].focus();
    }
    el.addEventListener("keydown", onKey);
    return () => el.removeEventListener("keydown", onKey);
  }, [menu, open]);
}
