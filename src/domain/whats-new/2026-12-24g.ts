import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24g",
  liveAt: "2026-12-24T14:48:27Z",
  items: [
    {
      title: "Finish a book by a date",
      how: "Pick a day for a book and see how many pages a day gets you there, and whether that fits how much you read now. Your clubs' dates show up on their own. Find it on the Goals page, or under More on a book's page.",
      icon: "check",
      action: { label: "Pick a book", to: "goals" },
    },
  ],
} satisfies WhatsNewEntry;
