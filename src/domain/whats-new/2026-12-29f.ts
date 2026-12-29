import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-29f",
  // A smoother book vote: about when its pull request merges.
  liveAt: "2026-12-29T16:00:00Z",
  items: [
    {
      title: "A smoother club vote",
      how: "Tap the covers in the order you want them, then drag to change your mind. Once your vote is in, you see your top three and how many have voted.",
      icon: "check",
      action: { label: "Open your clubs", to: "clubs" },
      feature: "club-vote",
    },
    {
      title: "Look back during a vote",
      how: "Tap 1 Nominate at the top of a vote to read about the books and see who suggested them. Your order waits under 2 Vote.",
      icon: "list",
      feature: "club-vote",
    },
  ],
} satisfies WhatsNewEntry;
