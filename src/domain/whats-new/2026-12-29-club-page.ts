import type { WhatsNewEntry } from "../whats-new";

export default {
  // The club page opens on the book, and its color is picked apart from the emblem: about when its pull request merges.
  liveAt: "2026-12-30T02:00:00Z",
  items: [
    {
      title: "Your club's page opens on the book",
      how: "The book you're reading and everyone's place in it come first, then your club's numbers. The shelf has its own card further down, with the book you finished last.",
      icon: "book",
      action: { label: "Open your clubs", to: "clubs" },
      feature: "club-books",
    },
    {
      title: "Pick a color for your club",
      how: "The owner and admins choose any color for the club's page in Club settings, under Club look. The emblem keeps its own ink.",
      icon: "sparkles",
      feature: "club-room",
    },
  ],
} satisfies WhatsNewEntry;
