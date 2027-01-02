import type { WhatsNewEntry } from "../whats-new";

export default {
  liveAt: "2027-01-01T23:30:00Z",
  items: [
    {
      title: "A shelf of what your club read together",
      how: "Your club's page now glows with its books, and its shelf holds only the ones you read as a club. Owners and admins: tap Add past books to put up what you read before Book Worms, then star the club's favorite.",
      icon: "book",
      feature: "club-past-books",
      action: { label: "Open your clubs", to: "clubs" },
    },
  ],
} satisfies WhatsNewEntry;
