import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24f",
  liveAt: "2026-12-24T14:33:33Z",
  items: [
    {
      title: "A page your friends can open",
      how: "On your profile, open Library card and switch on Let anyone open my page. Friends without an account can then see your Top 8, what you're reading and your latest books from its link.",
      icon: "people",
      action: { label: "Open Settings", to: "settings" },
    },
    {
      title: "Today's bookmark for your story",
      how: "In Stats, under Share as a picture, pick Today's bookmark. It has no background, so copy it and paste it over your own photo.",
      icon: "sparkles",
      action: { label: "Open Stats", to: "stats" },
    },
    {
      title: "Share your stack and your top shelf",
      how: "Also in Stats: your latest finishes as a stack of spines beside a ruler, and your best-rated books on a bookcase.",
      icon: "book",
      action: { label: "Open Stats", to: "stats" },
    },
  ],
} satisfies WhatsNewEntry;
