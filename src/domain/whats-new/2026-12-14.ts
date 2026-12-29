import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-14",
  liveAt: "2026-12-14T01:38:00Z",
  items: [
    {
      title: "Save the lines you love",
      how: "On a book's page, tap Add a quote. Friends who haven't read that far aren't shown it.",
      icon: "star",
      action: { label: "Your library", to: "library" },
    },
    {
      title: "Share a quote as a picture",
      how: "On any quote, choose Share as picture: square or tall, Night or Paper.",
      icon: "sparkles",
    },
    {
      title: "Quotes for your club and friends",
      how: "Post a quote to your club's discussion at its place in the book. Friends see when you save one.",
      icon: "people",
      action: { label: "Friends", to: "friends" },
    },
    {
      title: "Select text while you read",
      how: "Press and hold a word in the reader, then drag: highlight it, copy it, or save it as a quote.",
      icon: "book",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
