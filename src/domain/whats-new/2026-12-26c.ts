import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-26c",
  // The author page: when its pull request merged.
  liveAt: "2026-12-27T00:56:00Z",
  items: [
    {
      title: "See your place in an author's books",
      how: "Tap an author's name on any book. Each series is in order with the ones you've read ticked off, and Up next is the book after the one you're on.",
      icon: "book",
      action: { label: "Find an author", to: "search" },
    },
    {
      title: "Favorite an author from their page",
      how: "Tap Favorite and they join the favorite authors on your profile. You can also see your average rating and which friends read them.",
      icon: "star",
    },
  ],
} satisfies WhatsNewEntry;
