import type { WhatsNewEntry } from "../whats-new";

export default {
  // Friends' trophies: about when its pull request merges.
  liveAt: "2026-12-29T20:15:00Z",
  items: [
    {
      title: "See your friends' trophies",
      how: "Tap a trophy in Activity to see what it took. The numbers at the top of a profile open too: books read, this year, reading now and trophies.",
      icon: "star",
      action: { label: "Open Friends", to: "friends" },
      feature: "friend-trophies",
    },
  ],
} satisfies WhatsNewEntry;
