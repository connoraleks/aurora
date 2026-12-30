import type { WhatsNewEntry } from "../whats-new";

export default {
  liveAt: "2026-12-30T02:00:00Z",
  items: [
    {
      title: "Your club, on the book you're reading",
      how: "When your club is on the same book, Continue reading on Home shows where everyone is and when you meet or finish. Tap it to open the club.",
      icon: "people",
      feature: "home-book-club",
      action: { label: "Open Home", to: "home" },
    },
  ],
} satisfies WhatsNewEntry;
