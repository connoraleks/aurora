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
