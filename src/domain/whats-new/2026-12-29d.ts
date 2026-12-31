import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-29d",
  // Your books in numbers.
  liveAt: "2026-12-29T14:38:00Z",
  items: [
    {
      title: "Your books in numbers",
      headline: true,
      how: "In You, open your stats and choose Your books in numbers. See what you finished by rating, genre, author, decade and length, for a year or all time.",
      icon: "chart",
      action: { label: "Open your stats", to: "stats" },
      feature: "books-in-numbers",
    },
    {
      title: "Open the books behind a number",
      how: "Tap a bar, a genre or an author to see the books that made it, and sort them by rating or by when you finished.",
      icon: "list",
      feature: "books-in-numbers",
    },
    {
      title: "See what a friend reads most",
      how: "A friend's page shows the genres they read most and their average rating. Open their numbers from there. Private books are never counted.",
      icon: "people",
      action: { label: "Open Friends", to: "friends" },
      feature: ["books-in-numbers", "view-profile"],
    },
  ],
} satisfies WhatsNewEntry;
