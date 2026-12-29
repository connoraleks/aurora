import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-12",
  liveAt: "2026-12-12T23:40:00Z",
  items: [
    {
      title: "Discover, with smarter picks",
      how: "Tune your picks once, then tap More like this on any book you love.",
      icon: "sparkles",
      action: { label: "Open Discover", to: "discover" },
    },
    {
      title: "Bring your Goodreads shelf",
      how: "Export your library from Goodreads as a CSV, then pick the file here.",
      icon: "download",
      action: { label: "Import books", to: "import" },
    },
    {
      title: "Already read",
      how: "Find a book you finished before Book Worms and tap Already read. No progress needed.",
      icon: "check",
      action: { label: "Find a book", to: "find-book" },
    },
    {
      title: "Run your club",
      how: "Club settings now let you edit the club, add co-admins, hand it over or leave.",
      icon: "people",
      action: { label: "Your clubs", to: "clubs" },
    },
    {
      title: "Chapters and notes",
      how: "Log an audiobook by chapter, and add a note with any update.",
      icon: "list",
      action: { label: "Your library", to: "library" },
    },
    {
      title: "Picks up where you left off",
      how: "The app opens straight to the shelf you were last on.",
      icon: "bolt",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
