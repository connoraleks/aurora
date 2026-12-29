import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-15b",
  // Set when this merges to main (a later time only delays the pop-up).
  liveAt: "2026-12-15T17:30:00Z",
  items: [
    {
      title: "A simpler book page",
      how: "A book's page is four cards now: where you are, what it's about, your people, and More. Tap a row in More to open your quotes, shelves or reading log.",
      icon: "book",
      action: { label: "Your library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
