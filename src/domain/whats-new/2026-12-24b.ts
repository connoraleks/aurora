import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24b",
  // The Bookshelf widget's settings: when their pull request (402) merged.
  liveAt: "2026-12-24T06:50:00Z",
  items: [
    {
      title: "Make the Bookshelf widget yours",
      how: "Hold the widget on your Home Screen and tap Edit Widget. Choose which books stand on it, their order, spines or covers, the shelf, the background and a title of your own.",
      icon: "book",
      platforms: ["ios"],
    },
    {
      title: "Widgets in your theme's colors",
      how: "Hold a widget, tap Edit Widget and set Background to My app theme (Colors, on the Cover). It then looks like your app, on Today's rings and Reading goal too.",
      icon: "sparkles",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
