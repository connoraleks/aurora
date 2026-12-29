import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-26b",
  // iCloud library and exact place: when their pull request merged.
  liveAt: "2026-12-26T22:59:00Z",
  items: [
    {
      title: "Your ebooks and comics on every device",
      headline: true,
      how: "Keep them in your own iCloud and they show up on your other iPhones and iPads, ready to download. Turn it on in Settings, under Where your books live.",
      icon: "download",
      action: { label: "Open Settings", to: "settings" },
      platforms: ["ios"],
    },
    {
      title: "Pick up on the exact page",
      how: "Close a book on one device and it opens at the same page on the other, with a way back to where you were.",
      icon: "book",
      platforms: ["ios"],
    },
    {
      title: "Highlights in your theme's color",
      how: "New highlights in a book match your theme. Tap one, or select its words again, to change its color or choose Unhighlight.",
      icon: "sparkles",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
