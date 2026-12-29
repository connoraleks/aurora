import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-13",
  liveAt: "2026-12-13T09:00:00Z",
  items: [
    {
      title: "A weekly league with friends",
      how: "Join once, then see how your week of reading compares. Every format counts the same.",
      icon: "chart",
      action: { label: "Open the league", to: "league" },
    },
    {
      title: "Duels",
      how: "Challenge a friend to a week of reading, or race them through a book.",
      icon: "bolt",
      action: { label: "Challenge a friend", to: "league" },
    },
    {
      title: "Club quests",
      how: "Your club now reads toward a shared goal each month. Nothing to set up.",
      icon: "people",
      action: { label: "Your clubs", to: "clubs" },
    },
  ],
} satisfies WhatsNewEntry;
