import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-25e",
  // Comment while reading: about when its pull request merges.
  liveAt: "2026-12-25T08:00:00Z",
  items: [
    {
      title: "React and comment right on the page",
      headline: true,
      how: "In a book your club is reading, hold a word, drag to take in the line, then tap an emoji or Comment. Your club sees it at that line once they've read that far. While listening, tap Comment in the player.",
      icon: "people",
      action: { label: "Open your clubs", to: "clubs" },
      platforms: ["ios"],
    },
    {
      title: "Your club's marks from inside the book",
      how: "In a club's discussion, see the lines people picked in the iPhone app and add your own emoji or comment. A new comment can now be about the page you're on, a few pages or a chapter.",
      icon: "people",
      action: { label: "Open your clubs", to: "clubs" },
      platforms: ["web"],
    },
  ],
} satisfies WhatsNewEntry;
