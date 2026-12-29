import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24m",
  // Shelf back: about when its pull request merges.
  liveAt: "2026-12-24T20:20:00Z",
  items: [
    {
      title: "A back for your shelves",
      headline: true,
      how: "Shelves now have a soft back, so pale keepsakes and covers stand out from the page. Pick Blur, Wood, Color or None under Bookcase look, next to your shelf style.",
      icon: "sparkles",
      action: { label: "Open your Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
