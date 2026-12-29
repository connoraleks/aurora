import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-13b",
  liveAt: "2026-12-13T20:08:00Z",
  items: [
    {
      title: "A new book page",
      how: "Open any book: your progress, your club and what readers say are now in one scroll.",
      icon: "book",
      action: { label: "Your library", to: "library" },
    },
    {
      title: "Discover, redesigned",
      how: "Browse rows of picks, tap More like this on a book you love, or Not for me to see less of it.",
      icon: "sparkles",
      action: { label: "Open Discover", to: "discover" },
    },
    {
      title: "Get a copy",
      how: "Book pages now show where to find the book, including free classics and DRM-free stores.",
      icon: "download",
      action: { label: "Find a book", to: "find-book" },
    },
    {
      title: "The Story So Far",
      how: "Coming back to a book? Open it in the reader for a recap of only what you've read.",
      icon: "list",
      platforms: ["ios"],
    },
    {
      title: "Comics, one panel at a time",
      how: "Turn on Panel View in the comic reader, and read straight from an iCloud Drive folder.",
      icon: "star",
      platforms: ["ios"],
    },
    {
      title: "Book Worms on iPad",
      how: "The same app and the same account, laid out for the bigger screen.",
      icon: "check",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
