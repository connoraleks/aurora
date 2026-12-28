"use client";

import { useState, useSyncExternalStore } from "react";
import { Button } from "@/components/ui/button";
import { QuickRate } from "./quick-rate";
import { ReviewForm, type ReviewValues } from "./review-form";

function onHash(callback: () => void) {
  window.addEventListener("hashchange", callback);
  return () => window.removeEventListener("hashchange", callback);
}

/** True while the address ends in the given #anchor (links from Home, the Library, clubs). */
function useHash(hash: string) {
  return useSyncExternalStore(
    onHash,
    () => window.location.hash === hash,
    () => false,
  );
}

/**
 * The logging form, folded behind one "Log progress" button so the card stays short. Opens
 * by itself for links that end in #log. `actions` sit beside the button while it's closed.
 */
export function LogPanel({
  variant = "primary",
  button = true,
  actions,
  children,
}: {
  variant?: "primary" | "secondary";
  /** False for a book you've finished: the form then only opens from "Log progress" in the menu. */
  button?: boolean;
  actions?: React.ReactNode;
  children: React.ReactNode;
}) {
  const fromLink = useHash("#log");
  const [opened, setOpened] = useState(false);
  const open = opened || fromLink;

  function close() {
    // Drop the #log too, so the same link opens the form again later.
    if (window.location.hash === "#log") {
      window.history.replaceState(null, "", window.location.pathname + window.location.search);
      window.dispatchEvent(new HashChangeEvent("hashchange"));
    }
    setOpened(false);
  }

  if (!open) {
    if (!button && !actions) return null;
    return (
      <div className="flex flex-wrap items-center gap-2">
        {button && (
          <Button variant={variant} aria-expanded={false} onClick={() => setOpened(true)}>
            Log progress
          </Button>
        )}
        {actions}
      </div>
    );
  }
  return (
    <div id="log-form" className="flex flex-col gap-3 border-t border-line pt-4">
      <div className="flex items-center justify-between gap-3">
        <h3 className="text-sm font-semibold text-ink">Log progress</h3>
        <Button size="sm" variant="ghost" aria-expanded data-closes="log-form" onClick={close}>
          Close
        </Button>
      </div>
      {children}
    </div>
  );
}

/**
 * Your rating and review in the book's card: stars you tap to rate, and the full review
 * form (moods, pace, a written review) behind "Write a review".
 */
export function ReviewPanel({
  shelfId,
  bookId,
  initial,
  finished,
  startOpen = false,
}: {
  shelfId: string;
  bookId: string;
  initial: ReviewValues;
  /** Marked read: the form offers "Never read it?" when removing a rating. */
  finished: boolean;
  startOpen?: boolean;
}) {
  const [open, setOpen] = useState(startOpen);
  const tags = [...initial.moods, initial.pace && `${initial.pace} pace`].filter(Boolean);

  if (open) {
    return (
      <div id="review" className="flex scroll-mt-24 flex-col gap-4 border-t border-line pt-4">
        <div className="flex items-center justify-between gap-3">
          <h3 className="text-sm font-semibold text-ink">Your review</h3>
          <Button size="sm" variant="ghost" aria-expanded data-closes="review" onClick={() => setOpen(false)}>
            Close
          </Button>
        </div>
        <ReviewForm shelfId={shelfId} bookId={bookId} initial={initial} offerRemoveBook={finished} />
      </div>
    );
  }
  return (
    <div id="review" className="flex scroll-mt-24 flex-col gap-3 border-t border-line pt-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1">
        <span className="text-sm font-medium text-ink">{finished ? "Your rating" : "Rate it so far"}</span>
        <QuickRate shelfId={shelfId} bookId={bookId} initial={initial.rating} />
      </div>
      {tags.length > 0 && <p className="text-xs text-ink-faint first-letter:uppercase">{tags.join(" · ")}</p>}
      {initial.review && <p className="line-clamp-3 text-sm whitespace-pre-line text-ink-muted">{initial.review}</p>}
      <div>
        <Button size="sm" variant="secondary" aria-expanded={false} onClick={() => setOpen(true)}>
          {initial.review || tags.length > 0 ? "Edit review" : "Write a review"}
        </Button>
      </div>
    </div>
  );
}
