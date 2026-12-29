import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-19b",
  // Version 1.3: when its last feature (Save to Photos, PR 363) merged to main.
  liveAt: "2026-12-19T20:23:52Z",
  items: [
    {
      title: "Listen to your audiobooks",
      how: "Import your own M4B or MP3 audiobook with + in Library and play it here, with chapters, speed, a sleep timer and lock screen controls. A small player stays above the tabs, and your progress logs itself.",
      icon: "book",
      action: { label: "Open Library", to: "library" },
      platforms: ["ios"],
    },
    {
      title: "Your club on one page",
      how: "A club opens with the book you're reading and the next meeting up top, then one row each for the vote, meetings, books and people. The gear by its name opens Club settings.",
      icon: "people",
      action: { label: "Open Social", to: "clubs" },
    },
    {
      title: "Bring in your Audible library",
      how: "Ask Amazon for your Audible data, then import the file it sends you. Your audiobooks land in Library as read, reading or want to read.",
      icon: "download",
      action: { label: "Import books", to: "import" },
    },
    {
      title: "Chapters for every book",
      how: "Log progress by chapter on any book, in any format. Book Worms finds the Audible chapters for you, and the book page shows how many there are.",
      icon: "list",
      action: { label: "Open Library", to: "library" },
    },
    {
      title: "One page for every book",
      how: "A book looks the same from Search or your Library. Get a copy now shows on books you've read, too.",
      icon: "star",
      action: { label: "Open Search", to: "search" },
    },
    {
      title: "Save pictures to Photos",
      how: "Every share picture, like your Library card or a finished book, now has Save to Photos.",
      icon: "download",
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
