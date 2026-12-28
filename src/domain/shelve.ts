// Adding a book that's already in your library moves it instead of silently doing nothing.
// Shared wording for the website and the iPhone app (ShelveOutcome.notice in SocialAPI.swift).

const STATUS_TITLES: Record<string, string> = {
  reading: "Reading now",
  want_to_read: "Want to read",
  finished: "Read",
  did_not_finish: "Didn't finish",
};

const label = (status: string) => STATUS_TITLES[status] ?? status;

/** What to tell the reader after an add: `was` is the status the book had before, or null for a plain add. */
export function shelveNotice(was: string | null | undefined, now: string | null | undefined): string | null {
  if (!was || !now) return null;
  if (was === now) return `Already in ${label(now)}.`;
  if (was === "finished" && now === "reading") return "You'd already read this. Moved it to Reading now for a re-read.";
  return `It was in ${label(was)}. Moved it to ${label(now)}.`;
}

/** The note after a book moves to another status, with Undo beside it (ShelfUndo.swift on the iPhone). */
export function movedNotice(now: string): string {
  return now === "finished" ? "Finished. Nice one!" : `Moved to ${label(now)}`;
}

/** What Undo hands back after a move: the book, and how it stood (shelf_undo_point in the database). */
export interface ShelfUndo {
  shelfId: string;
  bookId: string;
  point: Record<string, unknown>;
}

export const DIDNT_SAVE = "That didn't save. Try again.";
export const DIDNT_REMOVE = "The book wasn't removed. Try again.";
