"use client";

import type { ComponentPropsWithoutRef, MouseEvent } from "react";

/**
 * Right-click a comment, note, quote, highlight or poll and its ⋯ menu opens, the way a
 * right-click on a book opens the book's (on the iPhone app, holding one does the same).
 * Put it on the element that holds the thing and its `MoreMenu`.
 *
 * The browser's own menu still comes up where it's the better answer: on a link (open in a
 * new tab), in a text box, and when some text is selected (copy).
 */
export function openOwnMenu(event: MouseEvent<HTMLElement>) {
  // A reply inside a comment has already opened its own.
  if (event.defaultPrevented) return;
  const target = event.target as HTMLElement;
  if (target.closest("a, input, textarea, select, [role=menu], [role=alertdialog]")) return;
  if (window.getSelection()?.toString().trim()) return;
  const button = event.currentTarget.querySelector<HTMLButtonElement>("button.more-menu");
  // Only this thing's own: not the menu of a reply further down inside it.
  if (!button || button.closest("[data-own-menu]") !== event.currentTarget) return;
  event.preventDefault();
  if (button.getAttribute("aria-expanded") !== "true") button.click();
}

/** The same, as an element of its own, for a page that renders on the server. */
export function RightClickMenu(props: ComponentPropsWithoutRef<"div">) {
  return <div data-own-menu onContextMenu={openOwnMenu} {...props} />;
}
