import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-20b",
  // The reading timer: when its pull request (374) merged.
  liveAt: "2026-12-20T01:36:40Z",
  items: [
    {
      title: "Time your reading",
      how: "Open a book you're reading and tap Start timer, wherever you read: paper, Kindle or Audible. Stop and log fills in the minutes, and your daily ring can count minutes instead of pages.",
      icon: "bolt",
      action: { label: "Open Library", to: "library" },
    },
    {
      title: "Your timer on the Lock Screen",
      how: "While the timer runs, it shows on your Lock Screen and in the Dynamic Island, where you can pause it without opening the app.",
      icon: "bolt",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
