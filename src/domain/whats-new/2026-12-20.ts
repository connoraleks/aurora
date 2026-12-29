import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-20",
  // Private books and streak fixes: set to the merge time of their pull request.
  liveAt: "2026-12-20T00:00:00Z",
  items: [
    {
      title: "Keep a book private",
      how: "Open a book, tap More, and turn on Private. Friends, clubs, feeds and share pictures won't show it, and it still counts in your own stats.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
    },
    {
      title: "Fix a missed streak day",
      how: "Read but forgot to log? On Stats, under Missed a day, mark any day from the past week as read. Your streak keeps going, with up to 4 fixes in any 30 days.",
      icon: "bolt",
      action: { label: "Open Stats", to: "stats" },
    },
  ],
} satisfies WhatsNewEntry;
