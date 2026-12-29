import type { WhatsNewEntry } from "../whats-new";

export default {
  // A new look for chats: about when its pull request merges.
  liveAt: "2026-12-29T22:00:00Z",
  items: [
    {
      title: "Chats have a new look",
      how: "Your messages wear your theme's color, and the photo and name float over the chat. Tap them to open your friend's page or your club.",
      icon: "sparkles",
      action: { label: "Open Messages", to: "messages" },
      feature: "message-friend",
    },
    {
      title: "Share a book with its cover",
      how: "Paste the link to a book's page into a chat. Everyone sees its cover and whether it's in their library, and a tap opens it.",
      icon: "book",
      action: { label: "Open Messages", to: "messages" },
      feature: "chat-book-card",
    },
    {
      title: "Swipe a chat for the times",
      how: "A chat shows one time above each stretch of talk. Swipe it to the left to see when every message was sent.",
      icon: "list",
      feature: "message-friend",
    },
  ],
} satisfies WhatsNewEntry;
