import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24p",
  // Bookends: about when its pull request merges.
  liveAt: "2026-12-24T21:30:00Z",
  items: [
    {
      title: "A bookend for starting, a bookend for finishing",
      how: "Your bookends are now two keepsakes. The left one comes with starting your first book and the right one with finishing it, and you can put each where you like, with your books in between. You can now set out seven keepsakes.",
      icon: "sparkles",
      action: { label: "Open your Library", to: "library" },
    },
  ],
} satisfies WhatsNewEntry;
