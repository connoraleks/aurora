import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-28c",
  // Add books on an open shelf: about when its pull request merges.
  liveAt: "2026-12-28T20:00:00Z",
  items: [
    {
      title: "Fill a shelf from the shelf",
      how: "Open one of your shelves and tap Add books. Search your library and new books together, and one tap puts a book on that shelf.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
