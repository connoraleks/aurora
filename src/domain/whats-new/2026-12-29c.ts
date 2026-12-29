import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-29c",
  // Shelves worth sharing.
  liveAt: "2026-12-29T04:01:00Z",
  items: [
    {
      title: "Share a shelf",
      headline: true,
      how: "In your Library, open a shelf's menu and choose Share this shelf. Number the books, say why each one is there, then share it with friends or copy its link.",
      icon: "list",
      action: { label: "Open your Library", to: "library" },
      feature: "share-shelves",
    },
    {
      title: "Make a friend's shelf yours",
      how: "A shelf a friend shares shows in Friends, under Activity, with how many of its books you've read. Add the ones you're missing to Want to read, or save a copy to change.",
      icon: "people",
      action: { label: "Open Friends", to: "friends" },
      feature: "share-shelves",
    },
    {
      title: "Suggest a book for a shelf",
      how: "On a friend's shelf, tap Suggest a book and say why it belongs. They decide whether it goes on, and you're told when it does.",
      icon: "book",
      feature: "share-shelves",
    },
  ],
} satisfies WhatsNewEntry;
