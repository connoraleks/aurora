import type { WhatsNewEntry } from "../whats-new";

export default {
  // A tied club vote goes to the book everyone likes: about when its pull request merges.
  liveAt: "2026-12-30T00:30:00Z",
  items: [
    {
      title: "A fairer way to settle a tied vote",
      how: "When two books in your club's vote have as many points, the one whose lowest ranking is better wins. The Winner page says what decided it.",
      icon: "people",
      feature: "club-vote",
    },
  ],
} satisfies WhatsNewEntry;
