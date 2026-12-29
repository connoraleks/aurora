import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24k",
  // Reading history: about when its pull request merges.
  liveAt: "2026-12-24T19:00:00Z",
  items: [
    {
      title: "Your reading, day by day",
      headline: true,
      how: "A calendar of each month, shaded by how much you read. Tap a day to see its books and everything you logged, and delete an entry that was a mistake. It's behind History on your stats.",
      icon: "chart",
      action: { label: "Open your stats", to: "stats" },
    },
  ],
} satisfies WhatsNewEntry;
