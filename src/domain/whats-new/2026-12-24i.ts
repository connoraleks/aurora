import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24i",
  liveAt: "2026-12-24T15:55:05Z",
  items: [
    {
      title: "Goals for the books you want to read",
      how: "Pick the books, or use one of your shelves, and see how many you've finished. Add a day if you like, and we'll tell you how often to finish one. It's under Books to read on the Goals page.",
      icon: "list",
      action: { label: "Pick your books", to: "goals" },
    },
  ],
} satisfies WhatsNewEntry;
