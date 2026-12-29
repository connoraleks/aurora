import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-28a",
  // Borrowing book files in a club: about when its pull request merges.
  liveAt: "2026-12-28T06:00:00Z",
  items: [
    {
      title: "Read your clubmates' books",
      headline: true,
      how: "Your club's library has a To borrow shelf. Tap a book to read or listen to it straight from its owner's iCloud, whenever a copy is free.",
      icon: "people",
      action: { label: "Open Clubs", to: "clubs" },
      platforms: ["ios"],
    },
    {
      title: "Take one offline",
      how: "Going somewhere with no signal? Ask its owner for 1, 3 or 7 days from the same page.",
      icon: "book",
      action: { label: "Open Clubs", to: "clubs" },
      platforms: ["ios"],
    },
    {
      title: "Share yours",
      how: "Tap Add in your club's library and choose Share one of your books. It's read from your own iCloud, and you always come first.",
      icon: "people",
      action: { label: "Open Clubs", to: "clubs" },
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
