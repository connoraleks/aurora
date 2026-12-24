"use client";

import { useEffect } from "react";
import { UNSAVED_TEXT, linkLeavesPage, textChanged } from "@/domain/unsaved-text";
import { opensElsewhere } from "@/lib/scroll-to-top";

/**
 * Asks before a page with typed text is left: a half-written review, comment, note or meeting.
 * Mounted once in the app layout, it watches every big text box on the page, so a form needs
 * nothing of its own:
 * - a box counts once you've typed in it and its words differ from when you clicked into it;
 * - sending the form (Save, Post) clears it, and so does a box that goes away (Cancel) or
 *   empties itself once it's sent (a chat);
 * - a link to another page of the site asks "Discard what you wrote?"; closing or reloading
 *   the tab, or leaving the site, gets the browser's own question.
 * The browser's Back button isn't asked about (a page can't hold it reliably).
 * On the iPhone, a sheet with typed text asks the same before it closes.
 */
export function UnsavedTextGuard() {
  useEffect(() => {
    // What each box held when you first clicked into it.
    let starts = new WeakMap<HTMLTextAreaElement, string>();
    const sent = new WeakSet<HTMLTextAreaElement>();

    const unsaved = () =>
      Array.from(document.querySelectorAll("textarea")).some((box) => {
        const start = starts.get(box);
        return start !== undefined && textChanged(box.value, start) && !(sent.has(box) && !box.value.trim());
      });

    const onFocus = (e: FocusEvent) => {
      const box = e.target;
      if (box instanceof HTMLTextAreaElement && !starts.has(box)) starts.set(box, box.value);
    };

    // Save or Post: what's in the form's boxes is on its way to being kept.
    const onSubmit = (e: SubmitEvent) => {
      if (!(e.target instanceof HTMLFormElement)) return;
      for (const box of e.target.querySelectorAll("textarea")) {
        starts.set(box, box.value);
        sent.add(box);
      }
    };

    const onClick = (e: MouseEvent) => {
      if (e.defaultPrevented || opensElsewhere(e)) return;
      const link = e.target instanceof Element ? e.target.closest("a[href]") : null;
      if (!(link instanceof HTMLAnchorElement) || (link.target && link.target !== "_self") || link.hasAttribute("download")) return;
      if (!linkLeavesPage(link.href, window.location.href) || !unsaved()) return;
      if (window.confirm(`${UNSAVED_TEXT.question} ${UNSAVED_TEXT.detail}`)) {
        // Going: nothing left to ask about, here or as the page unloads.
        starts = new WeakMap();
      } else {
        e.preventDefault();
        e.stopPropagation();
      }
    };

    const onUnload = (e: BeforeUnloadEvent) => {
      if (!unsaved()) return;
      e.preventDefault();
      // Older browsers ask only when this is set.
      e.returnValue = "";
    };

    document.addEventListener("focusin", onFocus);
    document.addEventListener("submit", onSubmit, true);
    // Before the link's own handler, so a "stay" stops the page change.
    document.addEventListener("click", onClick, true);
    window.addEventListener("beforeunload", onUnload);
    return () => {
      document.removeEventListener("focusin", onFocus);
      document.removeEventListener("submit", onSubmit, true);
      document.removeEventListener("click", onClick, true);
      window.removeEventListener("beforeunload", onUnload);
    };
  }, []);
  return null;
}
