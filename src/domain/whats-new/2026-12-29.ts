import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-29",
  // Reviews friends can answer: about when its pull request merges.
  liveAt: "2026-12-29T04:00:00Z",
  items: [
    {
      title: "Answer what a friend thought of a book",
      headline: true,
      how: "When a friend finishes a book, their rating and review show in Friends, under Activity. Cheer it, or tap Reply to tell them what you think.",
      icon: "people",
      action: { label: "Open Friends", to: "friends" },
      feature: "review-replies",
    },
    {
      title: "Hear back about your own reviews",
      how: "Friends can cheer and answer a review you write. You're told when they reply, and the whole conversation is on the review's page.",
      icon: "star",
      feature: "review-replies",
    },
    {
      title: "Know when a friend reviews a book",
      how: "In Settings, under Notifications, turn on Friends' reviews. Off, their reviews still show in Friends, under Activity.",
      icon: "bolt",
      action: { label: "Open Settings", to: "settings" },
      feature: "review-replies",
    },
  ],
} satisfies WhatsNewEntry;
