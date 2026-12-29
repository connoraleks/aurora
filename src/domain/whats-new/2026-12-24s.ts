import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-24s",
  // Messages and club chats: about when its pull request merges.
  liveAt: "2026-12-24T23:45:00Z",
  items: [
    {
      title: "Message your friends",
      headline: true,
      how: "Social has a third tab, Messages. Pick a friend and write. Settings, under Privacy, lets you turn messages off.",
      icon: "people",
      action: { label: "Open Messages", to: "messages" },
    },
    {
      title: "A chat for every club",
      how: "Each club has one chat for everyone, right under the current book on the club's page. Mute it from the menu at the top of the chat.",
      icon: "list",
      action: { label: "Open your clubs", to: "clubs" },
    },
    {
      title: "Talk about the book without spoiling it",
      how: "Tap the book beside the message box to say what you're writing about. Friends and members see the message once they've read as far as you had.",
      icon: "book",
      action: { label: "Open Messages", to: "messages" },
    },
  ],
} satisfies WhatsNewEntry;
