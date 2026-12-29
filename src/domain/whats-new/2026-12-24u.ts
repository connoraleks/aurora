import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24u",
  // Give to a friend: about when its pull request merges.
  liveAt: "2026-12-25T02:00:00Z",
  items: [
    {
      title: "Give a friend a book they want",
      how: "Open a friend's page, hold a book under Want to read (or right-click it) and pick “Give to” and their name. Choose print, audiobook or ebook, and buy it from the store.",
      icon: "book",
      action: { label: "See your friends", to: "friends" },
    },
  ],
} satisfies WhatsNewEntry;
