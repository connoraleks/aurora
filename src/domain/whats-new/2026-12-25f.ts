import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-25f",
  // Shelf labels: about when its pull request merges.
  liveAt: "2026-12-25T18:00:00Z",
  items: [
    {
      title: "One bookcase, with a label under every book",
      headline: true,
      how: "With a shelf style on, your rows join into one bookcase, and the edge under each book shows its title with your stars, how far you are, or the author. Pick a style in Make it yours.",
      icon: "book",
      action: { label: "Make it yours", to: "make-it-yours" },
    },
  ],
} satisfies WhatsNewEntry;
