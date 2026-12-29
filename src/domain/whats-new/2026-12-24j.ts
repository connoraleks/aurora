import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24j",
  // Read a little more: about when its pull request merges.
  liveAt: "2026-12-24T17:00:00Z",
  items: [
    {
      title: "Read a little more",
      how: "Start from what you read on an average day now, and aim a little higher by a day you pick. The Goals page shows each week next to the last.",
      icon: "chart",
      action: { label: "Set a goal", to: "goals" },
    },
  ],
} satisfies WhatsNewEntry;
