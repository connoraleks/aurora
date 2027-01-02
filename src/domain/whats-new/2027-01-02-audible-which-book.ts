import type { WhatsNewEntry } from "../whats-new";

export default {
  liveAt: "2027-01-02T12:00:00Z",
  items: [
    {
      title: "Audible screenshots find the right book",
      how: "Share a screenshot of Audible's player and Book Worms works out which of your books it is, with an Undo if it got it wrong. When it isn't sure it asks, and when the place is earlier than yours you can move back.",
      icon: "check",
      platforms: ["ios"],
      feature: "share-screenshot",
    },
  ],
} satisfies WhatsNewEntry;
