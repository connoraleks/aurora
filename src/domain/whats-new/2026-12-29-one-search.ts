import type { WhatsNewEntry } from "../whats-new";

export default {
  // One search for everything: about when its pull request merges.
  liveAt: "2026-12-29T21:30:00Z",
  items: [
    {
      title: "One search for everything",
      how: "Type a few letters and Top Results shows the best books, series, comics, authors and people together. Tap a pill to see more of one kind.",
      icon: "search",
      action: { label: "Try search", to: "search" },
      headline: true,
      feature: ["search", "search-people"],
    },
    {
      title: "Do more from a search result",
      how: "Tap + to put a book on Want to read. Hold it for more: you're reading it, you've read it, or it goes on one of your shelves.",
      icon: "check",
      action: { label: "Find a book", to: "find-book" },
      feature: "add-from-search",
    },
    {
      title: "Every series has a page",
      how: "Open a series from search to see its books in order, with yours marked, and add the ones you're missing in one tap.",
      icon: "list",
      feature: "series-page",
    },
  ],
} satisfies WhatsNewEntry;
