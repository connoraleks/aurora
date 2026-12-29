import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24l",
  // Background color as picked: about when its pull request merges.
  liveAt: "2026-12-24T19:50:00Z",
  items: [
    {
      title: "Your background, exactly the color you picked",
      how: "A color of your own now fills the page just as you chose it, in Night and in Paper. Night gives you dark cards on it and Paper light ones, and the Book Worms logo takes your accent color. Pick yours in Settings under Theme and colors.",
      icon: "sparkles",
      action: { label: "Open Settings", to: "settings" },
    },
  ],
} satisfies WhatsNewEntry;
