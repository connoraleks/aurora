import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-14b",
  liveAt: "2026-12-14T02:20:52Z",
  items: [
    {
      title: "Arrange your library your way",
      how: "In your Library's Arrange menu, pick Year read, Status, Series, Author or My shelves, and the order inside each shelf.",
      icon: "list",
      action: { label: "Your library", to: "library" },
    },
    {
      title: "Stack every series",
      how: "Turn on Stack series in the Arrange menu and each series becomes one stack. Books you add later join by themselves.",
      icon: "book",
    },
    {
      title: "A stack can span years",
      how: "Drop a Read book on the middle of another, even from a different year. Each book still counts in the year you read it.",
      icon: "check",
    },
  ],
} satisfies WhatsNewEntry;
