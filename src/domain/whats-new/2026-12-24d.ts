import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24d",
  liveAt: "2026-12-24T13:48:26Z",
  items: [
    {
      title: "All your goals in one place",
      how: "Your yearly, daily and club goals now have their own page. Open Goals from Home or the You tab to see how you're doing and change them.",
      icon: "star",
      action: { label: "See your goals", to: "goals" },
    },
  ],
} satisfies WhatsNewEntry;
