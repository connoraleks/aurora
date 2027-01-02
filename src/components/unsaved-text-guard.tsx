"use client";

import { useEffect } from "react";
import { TEXT_NOT_SAVED, UNSAVED_TEXT, linkLeavesPage, textChanged } from "@/domain/unsaved-text";
import { opensElsewhere } from "@/lib/scroll-to-top";

/**
 * Asks before a page with typed text is left: a half-written review, comment, note or meeting.
 * Mounted once in the app layout, it watches every big text box on the page, so a form needs
 * nothing of its own:
 * - a box counts once you've typed in it and its words differ from when you clicked into it;
 * - sending the form (Save, Post) clears it, and so does a box that goes away (Cancel) or
 *   empties itself once it's sent (a chat);
 * - a save that didn't work (use-kept-form.ts) leaves its boxes counting as before;
 * - a Close button that puts a form away names it (`data-closes="log-form"`, the id of what it
 *   closes), and asks when there are words in that form;
 * - a link to another page of the site asks "Discard what you wrote?"; closing or reloading
 *   the tab, or leaving the site, gets the browser's own question;
 * - something else that would be lost (books picked and not added yet) asks the same way once the
 *   page says so, with its own question: `data-unsaved="Leave without adding these books?"`.
 * The browser's Back button isn't asked about (a page can't hold it reliably).
 * On the iPhone, a sheet with typed text asks the same before it closes.
 */
export function UnsavedTextGuard() {
  useEffect(() => {
    // What each box held when you first clicked into it.
    let starts = new WeakMap<HTMLTextAreaElement, string>();
    // The same, from before the form was last sent.
    const before = new WeakMap<HTMLTextAreaElement, string>();
    const sent = new WeakSet<HTMLTextAreaElement>();

    const unsaved = (within: ParentNode | null = document) =>
      Array.from(within?.querySelectorAll("textarea") ?? []).some((box) => {
        const start = starts.get(box);
        return start !== undefined && textChanged(box.value, start) && !(sent.has(box) && !box.value.trim());
      });

    // One whose question was answered "leave" isn't asked about again.
    let letGo: Element | null = null;
    const marked = () => Array.from(document.querySelectorAll("[data-unsaved]")).find((el) => el !== letGo) ?? null;

    const onFocus = (e: FocusEvent) => {
      const box = e.target;
      if (box instanceof HTMLTextAreaElement && !starts.has(box)) starts.set(box, box.value);
    };

    // Save or Post: what's in the form's boxes is on its way to being kept.
    const onSubmit = (e: SubmitEvent) => {
      if (!(e.target instanceof HTMLFormElement)) return;
      for (const box of e.target.querySelectorAll("textarea")) {
        before.set(box, starts.get(box) ?? box.value);
        starts.set(box, box.value);
        sent.add(box);
      }
    };

    const onNotSaved = (e: Event) => {
      if (!(e.target instanceof HTMLFormElement)) return;
      for (const box of e.target.querySelectorAll("textarea")) {
        starts.set(box, before.get(box) ?? "");
        sent.delete(box);
      }
    };

    const onClick = (e: MouseEvent) => {
      if (e.defaultPrevented) return;
      const closer = e.target instanceof Element ? e.target.closest("[data-closes]") : null;
      if (closer && unsaved(document.getElementById(closer.getAttribute("data-closes")!)) && !window.confirm(UNSAVED_TEXT.question)) {
        e.preventDefault();
        e.stopPropagation();
        return;
      }
      if (opensElsewhere(e)) return;
      const link = e.target instanceof Element ? e.target.closest("a[href]") : null;
      if (!(link instanceof HTMLAnchorElement) || (link.target && link.target !== "_self") || link.hasAttribute("download")) return;
      if (!linkLeavesPage(link.href, window.location.href)) return;
      const kept = marked();
      const question = unsaved() ? `${UNSAVED_TEXT.question} ${UNSAVED_TEXT.detail}` : kept?.getAttribute("data-unsaved");
      if (!question) return;
      if (window.confirm(question)) {
        // Going: nothing left to ask about, here or as the page unloads.
        starts = new WeakMap();
        letGo = kept;
      } else {
        e.preventDefault();
        e.stopPropagation();
      }
    };

    const onUnload = (e: BeforeUnloadEvent) => {
      if (!unsaved() && !marked()) return;
      e.preventDefault();
      // Older browsers ask only when this is set.
      e.returnValue = "";
    };

    document.addEventListener("focusin", onFocus);
    document.addEventListener("submit", onSubmit, true);
    document.addEventListener(TEXT_NOT_SAVED, onNotSaved);
    // Before the link's own handler, so a "stay" stops the page change.
    document.addEventListener("click", onClick, true);
    window.addEventListener("beforeunload", onUnload);
    return () => {
      document.removeEventListener("focusin", onFocus);
      document.removeEventListener("submit", onSubmit, true);
      document.removeEventListener(TEXT_NOT_SAVED, onNotSaved);
      document.removeEventListener("click", onClick, true);
      window.removeEventListener("beforeunload", onUnload);
    };
  }, []);
  return null;
}
