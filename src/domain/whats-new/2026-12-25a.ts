import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-25a",
  // Softer Paper: about when its pull request merges.
  liveAt: "2026-12-25T02:30:00Z",
  items: [
    {
      title: "Paper is easier on the eyes",
      how: "Cards are now a warm paper color instead of near white, and colored words and buttons stand out more. Choose Paper in Settings, under Theme and colors.",
      icon: "sparkles",
      action: { label: "Open settings", to: "settings" },
    },
  ],
} satisfies WhatsNewEntry;
