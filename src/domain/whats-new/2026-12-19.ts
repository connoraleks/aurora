import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-19",
  // The Search tab and author pages (PR 351, merged at this time).
  liveAt: "2026-12-19T14:44:55Z",
  items: [
    {
      title: "Search everything in one place",
      headline: true,
      how: "The new Search tab finds books, authors and comics, books in your library, people, your clubs and pages of the app from one box. Tap a book to see its page before you add it.",
      icon: "search",
      action: { label: "Open Search", to: "search" },
    },
    {
      title: "Author pages",
      how: "Tap an author's name on a book, or find them in Search, to see their books: the ones in your library first, then the rest.",
      icon: "book",
      action: { label: "Open Search", to: "search" },
    },
  ],
} satisfies WhatsNewEntry;
