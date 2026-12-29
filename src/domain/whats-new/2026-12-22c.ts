import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-22c",
  // Library: the shelf's name, search and one options button.
  liveAt: "2026-12-23T03:00:00Z",
  items: [
    {
      title: "A simpler Library",
      how: "Tap All books at the top to switch shelves, make a new one or put them in order. The button with the sliders holds everything else: which books show, how they're grouped and sorted, covers, spines or a list, and your bookcase's look.",
      icon: "list",
      action: { label: "Open Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
