import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24n",
  // Seasonal Shelf icons: about when their pull request merges.
  liveAt: "2026-12-24T21:00:00Z",
  items: [
    {
      title: "App icons for every season",
      headline: true,
      how: "The Shelf icon now comes in spring, summer, autumn and winter, snow and all. Pick yours in Settings, under Appearance.",
      icon: "sparkles",
      action: { label: "Open Settings", to: "settings" },
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
