import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24t",
  // My pace: about when its pull request merges.
  liveAt: "2026-12-25T00:20:00Z",
  items: [
    {
      title: "Read at a pace you set",
      how: "In a book, tap the page, then the headphones, and choose My pace. The highlight moves at the words a minute you pick and turns the pages for you. It can speed up slowly as you read.",
      icon: "bolt",
      action: { label: "Open your library", to: "library" },
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
