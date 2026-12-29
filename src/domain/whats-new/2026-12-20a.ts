import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-20a",
  // Buddy reads with dates and weeks: when its pull request (373) merged.
  liveAt: "2026-12-20T00:58:33Z",
  items: [
    {
      title: "Buddy reads with a schedule",
      how: "Read a book with up to 20 friends. Pick dates, split it into weeks by chapter, and everyone gets a reminder when each week starts. Name co-hosts to help, and ratings stay hidden until you finish.",
      icon: "people",
      action: { label: "Open Friends", to: "friends" },
    },
  ],
} satisfies WhatsNewEntry;
