import type { WhatsNewEntry } from "../whats-new";

export default {
  liveAt: "2026-12-31T18:00:00Z",
  items: [
    {
      title: "Fill your 2027 shelf",
      how: "Pick how many books to read this year on the card on Home, and watch them fill a shelf. Pages and hours work too.",
      icon: "star",
      feature: "goal-prompt",
      action: { label: "Set a goal", to: "goals" },
    },
  ],
} satisfies WhatsNewEntry;
