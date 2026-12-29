import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-25c",
  // The personalization update: Make it yours, and ready-made profile pictures.
  liveAt: "2026-12-25T04:00:00Z",
  items: [
    {
      title: "The personalization update",
      headline: true,
      how: "Every color choice is in one place now, with ready-made profile pictures and more shelves, keepsakes, app icons and widgets to choose from.",
      icon: "sparkles",
      action: { label: "Make it yours", to: "make-it-yours" },
      platforms: ["ios"],
    },
    {
      title: "The personalization update",
      headline: true,
      how: "Every color choice is in one place now, with ready-made profile pictures and more shelves and keepsakes to choose from.",
      icon: "sparkles",
      action: { label: "Make it yours", to: "make-it-yours" },
      platforms: ["web"],
    },
    {
      title: "Pick a ready-made profile picture",
      headline: true,
      how: "In Settings, choose Add a picture or Change picture. Pick one of twelve drawings and a color, upload a photo, or use your bookplate.",
      icon: "sparkles",
      action: { label: "Open Settings", to: "settings" },
    },
  ],
} satisfies WhatsNewEntry;
