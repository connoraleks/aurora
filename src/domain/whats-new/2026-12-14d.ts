import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-14d",
  liveAt: "2026-12-14T02:53:58Z",
  items: [
    {
      title: "Genre shelves",
      how: "Arrange your Library, or the bookcase on your profile, by Genre. Books get their genre from the catalog, and you can change a book's shelf with Genre in its ⋯ menu.",
      icon: "book",
      action: { label: "Your library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
