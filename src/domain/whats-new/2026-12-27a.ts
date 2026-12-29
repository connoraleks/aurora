import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-27a",
  // Shelf edge: when the last of its pull requests merged.
  liveAt: "2026-12-27T03:07:00Z",
  items: [
    {
      title: "Labels or thin shelves, your pick",
      how: "Under Shelf edge in Make it yours, keep the labels with titles and stars, or go back to slim shelves with the rating or the name below every book. Your profile shows the one you pick.",
      icon: "book",
      action: { label: "Make it yours", to: "make-it-yours" },
    },
  ],
} satisfies WhatsNewEntry;
