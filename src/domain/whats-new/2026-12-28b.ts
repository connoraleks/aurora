import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-28b",
  // The club's room: about when its pull request merges.
  liveAt: "2026-12-28T07:00:00Z",
  items: [
    {
      title: "Your club has a room of its own",
      headline: true,
      how: "Open your club: this week's book stands on the shelf, over your portraits and trophies, in your emblem's color. Below are the books you have in common.",
      icon: "people",
      action: { label: "Open Clubs", to: "clubs" },
    },
    {
      title: "Decorate it",
      how: "Owners and admins pick the shelf and two keepsakes. Tap Decorate on the club's page.",
      icon: "sparkles",
      action: { label: "Open Clubs", to: "clubs" },
    },
    {
      title: "Share your club card",
      how: "Club card makes a picture of your club: what it has read and the books you share. It names nobody.",
      icon: "star",
    },
  ],
} satisfies WhatsNewEntry;
