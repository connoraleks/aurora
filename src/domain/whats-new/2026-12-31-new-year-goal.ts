import type { WhatsNewEntry } from "../whats-new";

export default {
  liveAt: "2026-12-31T18:00:00Z",
  items: [
    {
      title: "Set your 2027 reading goal",
      how: "Pick a number of books, pages or hours for the year from the card on Home, or on your Goals page any time.",
      icon: "star",
      feature: "goal-prompt",
      action: { label: "Set a goal", to: "goals" },
    },
  ],
} satisfies WhatsNewEntry;
