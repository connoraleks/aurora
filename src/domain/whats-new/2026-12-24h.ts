import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24h",
  liveAt: "2026-12-24T15:20:14Z",
  items: [
    {
      title: "Let friends pick your next read",
      how: "In Discover, tap Ask friends, choose two to four books and send the link. Anyone can vote, no account needed, and you watch the count.",
      icon: "people",
      action: { label: "Open Discover", to: "discover" },
    },
    {
      title: "Your year in color",
      how: "In Stats, under Share as a picture: a square for every day of the year, in the color of the book you were reading. Books you imported count too.",
      icon: "sparkles",
      action: { label: "Open Stats", to: "stats" },
    },
    {
      title: "Turn your library card over",
      how: "On your profile, open Library card and pick Back: your latest finishes, stamped in with their dates and your stars.",
      icon: "book",
    },
    {
      title: "Your library card in Apple Wallet",
      how: "On your profile, open Library card and tap Add to Apple Wallet. It has a code that opens your page. Add it again whenever you want newer numbers on it.",
      icon: "star",
      platforms: ["ios"],
    },
    {
      title: "See how well you match a friend",
      how: "On a friend's profile, tap Reading match: how close your ratings are, what you both loved and your biggest argument.",
      icon: "people",
      action: { label: "Open Friends", to: "friends" },
    },
    {
      title: "Share how your club rated a book",
      how: "On your club's Books page, tap Share how we rated it under Finished. Every rating is a dot on one line, and nobody is named.",
      icon: "star",
      action: { label: "Open Clubs", to: "clubs" },
    },
  ],
} satisfies WhatsNewEntry;
