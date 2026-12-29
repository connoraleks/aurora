import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-17",
  // Version 1.2. When its last feature (the personalization batch) merged to main.
  liveAt: "2026-12-17T15:50:42Z",
  items: [
    {
      title: "A 2027 goal for your whole club",
      how: "A club's owner or admins can set a goal for the year, in books finished or pages read. Everyone's reading counts toward it, and the club page shows how far along you are.",
      icon: "chart",
      action: { label: "Open Social", to: "clubs" },
    },
    {
      title: "Your reader portrait",
      how: "Your page now has a card written from what you've logged: the genres you lean to, when you read, your pace and more. It appears once you've finished three books, and you can share it as a picture.",
      icon: "sparkles",
    },
    {
      title: "Make your page yours",
      how: "In Customize your page, arrange the panels, add favorites and a featured review, make a bookplate, and stand your bookcase on real shelves with keepsakes you've earned.",
      icon: "star",
    },
    {
      title: "Your theme, your Home, your icon",
      how: "Use your theme across the whole app, and put Home's cards in your own order with Arrange Home at the bottom of Home. On iPhone you can also pick a new app icon in Settings, under Appearance.",
      icon: "bolt",
      action: { label: "Open Settings", to: "settings" },
    },
    {
      title: "Goals your way",
      how: "Set the year's goal in books, pages or hours, and choose how many reading days a week close your week ring.",
      icon: "check",
      action: { label: "Open Stats", to: "stats" },
    },
    {
      title: "More moments to share",
      how: "Share a finished book, your streak, your month in books or your library card as a picture. Look for Share as picture on a book, on Stats and on your page.",
      icon: "book",
    },
  ],
} satisfies WhatsNewEntry;
