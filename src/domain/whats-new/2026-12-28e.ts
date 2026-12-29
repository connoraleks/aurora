import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-28e",
  // How you read your books: about when its pull request merges.
  liveAt: "2026-12-28T21:00:00Z",
  items: [
    {
      title: "Say how you read your books",
      how: "In your Library, choose Select books, pick as many as you like and set their Format: Paper, Ebook or Audiobook. Your reader portrait counts it.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
    },
    {
      title: "No more guessing Paper",
      how: "A book you import or finish keeps its format open until you say. For one book, it's under Edit details.",
      icon: "check",
    },
    {
      title: "Listening counts as audiobook",
      how: "When the page follows your audiobook, your reader portrait counts that part of the book as audiobook.",
      icon: "chart",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
