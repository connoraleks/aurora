import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-22b",
  // Spines view.
  liveAt: "2026-12-22T22:00:00Z",
  items: [
    {
      title: "Your books, spine out",
      how: "In Library, switch the view to Spines. What you're reading stands face out, and every other book shows its spine: as thick as its page count, in its cover's colors, with type that fits its genre.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
