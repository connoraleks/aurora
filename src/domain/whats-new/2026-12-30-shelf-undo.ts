import type { WhatsNewEntry } from "../whats-new";

export default {
  liveAt: "2026-12-30T05:00:00Z",
  items: [
    {
      title: "Taken off a shelf by mistake?",
      how: "On your shelf's page, Undo puts the book back where it stood, with your note. In the iPhone app you can also drag a book to a new place by its handle.",
      icon: "list",
      feature: "share-shelves",
      action: { label: "Open Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
