import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-26a",
  // Profile banner and lit shelves: when their pull request merged.
  liveAt: "2026-12-26T20:45:00Z",
  items: [
    {
      title: "Your books are the banner on your profile",
      headline: true,
      how: "Your Top 8 and favorites run behind your name, and favorite authors and series show as stacks of your own copies. Pick favorites with Customize on your profile.",
      icon: "star",
    },
    {
      title: "What you're reading lights up",
      how: "In your Library, the books you're reading glow in their cover's colors. With a glass shelf, every book is mirrored in it too.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
