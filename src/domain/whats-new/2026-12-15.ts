import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-15",
  // Set when this merges to main (a later time only delays the pop-up).
  liveAt: "2026-12-15T12:00:00Z",
  items: [
    {
      title: "Clubs and friends are now Social",
      how: "The Social tab holds both: switch between Friends and Clubs at the top. It opens on your friends.",
      icon: "people",
      action: { label: "Open Social", to: "friends" },
    },
    {
      title: "You: your own tab",
      how: "Your profile is the fourth tab now, so it's one tap from anywhere. Settings, your password and sign out are behind its gear button.",
      icon: "star",
    },
  ],
} satisfies WhatsNewEntry;
