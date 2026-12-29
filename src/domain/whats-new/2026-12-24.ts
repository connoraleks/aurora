import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24",
  // Theme choices moved from Settings to your profile; stronger backdrop colors and a Cards choice.
  liveAt: "2026-12-24T06:35:00Z",
  items: [
    {
      title: "One place for your theme",
      headline: true,
      how: "Night or Paper and the background moved out of Settings and into your profile. Open Customize your page, then Theme, to pick them with your backdrop, accent and font. Settings has a shortcut.",
      icon: "sparkles",
      action: { label: "Open Settings", to: "settings" },
    },
    {
      title: "Your colors, everywhere",
      how: "Your backdrop color now fills every screen instead of fading to black. Cards can be see-through, solid, your accent or any color you like: pick under Cards in the same place.",
      icon: "star",
    },
  ],
} satisfies WhatsNewEntry;
