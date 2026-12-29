import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24o",
  // Read along (#411): about when its pull request merges.
  liveAt: "2026-12-24T21:05:00Z",
  items: [
    {
      title: "Read along with your audiobook",
      headline: true,
      how: "Play an audiobook in its own app, open the same book here, tap the page and then the headphones. Tap the line you hear and the pages turn by themselves. On iOS 27 it can listen instead, and light up each word as it's read.",
      icon: "book",
      action: { label: "Open your library", to: "library" },
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
