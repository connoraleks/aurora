import type { WhatsNewEntry } from "../whats-new";

export default {
  liveAt: "2027-01-02T01:00:00Z",
  items: [
    {
      title: "Your club's books across its page",
      how: "The covers of what you read together now run along the top, with three tabs under them: Reading for this week's book and what's waiting for you, Shelf for everything you finished, and Members.",
      icon: "book",
      feature: "club-tabs",
      action: { label: "Open your clubs", to: "clubs" },
    },
  ],
} satisfies WhatsNewEntry;
