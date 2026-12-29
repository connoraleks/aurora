import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-27f",
  // Club library: about when its pull request merges.
  liveAt: "2026-12-27T18:30:00Z",
  items: [
    {
      title: "A library for your club",
      headline: true,
      how: "Your club's page has a Club library now: what you're reading together, and free classics everyone can open. Tap one to see who's reading it.",
      icon: "book",
      action: { label: "Open Clubs", to: "clubs" },
    },
    {
      title: "Add a free book",
      how: "Any member can put a book in the club library. Search for one with a free ebook or audiobook, or start with a classic we picked.",
      icon: "sparkles",
    },
  ],
} satisfies WhatsNewEntry;
