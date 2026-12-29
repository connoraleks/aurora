import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-28d",
  // Book awards: about when its pull request merges.
  liveAt: "2026-12-28T20:30:00Z",
  items: [
    {
      title: "Find your next read among the prize winners",
      headline: true,
      how: "Tap Awards in Discover: the Pulitzer, the Booker, the Hugo and more, with the winners and nominees of each year.",
      icon: "star",
      action: { label: "Open Discover", to: "discover" },
    },
    {
      title: "See what a book won",
      how: "A book's page now lists its awards. Tap one to see what else was up for it that year.",
      icon: "book",
    },
  ],
} satisfies WhatsNewEntry;
