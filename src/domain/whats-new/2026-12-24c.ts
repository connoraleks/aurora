import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24c",
  // Your theme inside the book and comic readers: when their pull request merges.
  liveAt: "2026-12-24T08:30:00Z",
  items: [
    {
      title: "Your theme in the reader",
      how: "The reader's buttons, progress bar, settings, contents and search now wear your colors and heading font, in books and comics. The page you read keeps its own Paper, Sepia or Night.",
      icon: "book",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
