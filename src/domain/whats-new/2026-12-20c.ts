import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-20c",
  // Highlights kept with your account.
  liveAt: "2026-12-20T01:45:00Z",
  items: [
    {
      title: "Highlights that follow you",
      how: "Highlights, notes, bookmarks and saved words from the reader are now kept with your account, so they're on every iPhone and iPad you sign in to. Only you see them. You can turn this off in Settings, under Reading.",
      icon: "sparkles",
      action: { label: "Open Library", to: "library" },
      platforms: ["ios"],
    },
    {
      title: "Your highlights on the book's page",
      how: "Open a book you've highlighted and look under More for Your highlights. Add a note, copy a passage or remove one.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
