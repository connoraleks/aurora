import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-15c",
  // Set when this merges to main (a later time only delays the pop-up).
  liveAt: "2026-12-15T22:00:00Z",
  items: [
    {
      title: "Recommend a book to a friend",
      how: "On any book, tap Share with friends and pick who should read it. They get it with your note and can add it to Want to read in one tap.",
      icon: "people",
      action: { label: "Open Social", to: "friends" },
    },
    {
      title: "Notes that wait at a spot",
      how: "Leave a friend a note at a place in a book. They're told it's waiting, and it opens when their own reading gets there. No spoilers.",
      icon: "sparkles",
    },
    {
      title: "Buddy reads",
      how: "Read a book with up to five friends. Everyone who joins sees each other's place in it, side by side.",
      icon: "book",
    },
  ],
} satisfies WhatsNewEntry;
