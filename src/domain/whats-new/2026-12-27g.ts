import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-27g",
  // The lending shelf: about when its pull request merges.
  liveAt: "2026-12-27T18:45:00Z",
  items: [
    {
      title: "Borrow paper books and comics from friends",
      headline: true,
      how: "Social, then Friends' lending shelf. Ask for a book, or join its waitlist while someone has it.",
      icon: "people",
      action: { label: "Open Friends", to: "friends" },
    },
    {
      title: "Lend your own",
      how: "Open a book, then Lend this copy under More. You say yes to each person, and you can ask for it back at any time.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
    },
    {
      title: "Free classics to share",
      how: "Books out of copyright are on the lending shelf too. Send one to a friend and they get a link to the free edition.",
      icon: "sparkles",
      action: { label: "Open Friends", to: "friends" },
    },
  ],
} satisfies WhatsNewEntry;
