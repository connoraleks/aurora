/**
 * Typed text isn't thrown away without a question. On the website: with a half-written review,
 * comment or note on the page, following a link or closing the tab asks first
 * (components/unsaved-text-guard.tsx). The iPhone asks before a sheet with typed text closes
 * (TypedText.swift), in the same words.
 */

/** Whether what's typed differs from what the box started with. Blank space around the words doesn't count. */
export function textChanged(now: string, start = ""): boolean {
  return now.trim() !== start.trim();
}

export const UNSAVED_TEXT = {
  question: "Discard what you wrote?",
  detail: "Leave this page and it's gone.",
} as const;

/** Sent by a form whose save didn't work: its words are still unsaved (components/use-kept-form.ts). */
export const TEXT_NOT_SAVED = "text-not-saved";

/**
 * Whether following `href` from `current` (both absolute) would take the typed text with it:
 * another page of this site, opened in this tab. A link to a spot on the same page keeps the
 * text, and a link to another site is asked about by the browser itself as the page unloads.
 */
export function linkLeavesPage(href: string, current: string): boolean {
  let to: URL;
  let from: URL;
  try {
    to = new URL(href, current);
    from = new URL(current);
  } catch {
    return false;
  }
  if (to.origin !== from.origin) return false;
  return to.pathname !== from.pathname || to.search !== from.search;
}
