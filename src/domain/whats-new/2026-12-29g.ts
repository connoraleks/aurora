import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-29g",
  // Finish times and reading speed: about when its pull request merges.
  liveAt: "2026-12-29T16:30:00Z",
  items: [
    {
      title: "See who finished it fastest",
      headline: true,
      how: "Open a book and look under With your people: how many days it took you and your friends, whatever the format. A club gets its list once it has met.",
      icon: "people",
      feature: "finish-times",
    },
    {
      title: "Your pages an hour",
      how: "Read or listen in the iPhone app, or log from an Audible screenshot that shows its speed. Your speed is on Stats, for reading and for listening. Only you see it.",
      icon: "chart",
      feature: ["reading-speed", "read-ebook"],
      action: { label: "Open Stats", to: "stats" },
    },
    {
      title: "The clock starts when you do",
      how: "Moving a book to Reading now marks its first day, and reading it again starts a fresh count.",
      icon: "book",
      feature: "finish-times",
      action: { label: "Open Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
