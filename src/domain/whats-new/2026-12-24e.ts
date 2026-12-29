import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24e",
  liveAt: "2026-12-24T14:01:33Z",
  items: [
    {
      title: "Add your own file on a book's page",
      how: "Downloaded the ebook, comic or audiobook? Open the book and tap Add your file. It joins the copy you're already tracking and opens where you are.",
      icon: "download",
      action: { label: "Open Library", to: "library" },
      platforms: ["ios"],
    },
    {
      title: "Open downloads in Book Worms",
      how: "In Files, tap a downloaded ebook, comic or audiobook, or hold it and choose Open With. Book Worms is now in the list, and a book you track gets its file without asking.",
      icon: "book",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
