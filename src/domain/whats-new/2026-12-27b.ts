import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-27b",
  // Shelf style in the Library's options: when its pull request merged.
  liveAt: "2026-12-27T03:45:00Z",
  items: [
    {
      title: "Change your shelves from the Library",
      how: "Open the options button beside search and tap a shelf style to change your shelves at once. Bookcase look is in Settings, under Theme and colors, too.",
      icon: "book",
      action: { label: "Open your Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
