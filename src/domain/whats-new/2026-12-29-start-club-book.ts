import type { WhatsNewEntry } from "../whats-new";

export default {
  // From the vote's winner to the club's next book: about when its pull request merges.
  liveAt: "2026-12-29T21:00:00Z",
  items: [
    {
      title: "Start the book that won",
      how: "When your club is done with its book, an admin taps Start on the vote's winner, on the club's page or under Vote, and picks a day to finish it by.",
      icon: "book",
      action: { label: "Open your clubs", to: "clubs" },
      feature: ["club-books", "club-vote"],
    },
    {
      title: "Hear when your club starts a book",
      how: "Everyone in the club gets a note when the next book starts, with the day to finish it by. Until then, the vote's page says what it's waiting for.",
      icon: "bolt",
      feature: "club-books",
    },
  ],
} satisfies WhatsNewEntry;
