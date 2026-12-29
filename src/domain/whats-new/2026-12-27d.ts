import type { WhatsNewEntry } from "../whats-new";

export default {
  id: "2026-12-27d",
  // Home servers and "Where your books live": when their pull request merged.
  liveAt: "2026-12-27T16:50:00Z",
  items: [
    {
      title: "Your home server's books, in the app",
      headline: true,
      how: "Connect your Audiobookshelf server and its audiobooks, ebooks and comics download when you open them. The ones you track find their file by themselves.",
      icon: "download",
      action: { label: "Open Settings", to: "settings" },
      platforms: ["ios"],
    },
    {
      title: "Books from your Dropbox",
      how: "Connect it once and put ebooks, comics and audiobooks in its Book Worms folder. The app sees that folder and nothing else.",
      icon: "download",
      action: { label: "Open Settings", to: "settings" },
      platforms: ["ios"],
    },
    {
      title: "One page for where your books live",
      how: "iCloud, your home server, Dropbox and folders from Google Drive, OneDrive or a computer, all in Settings. See what's in each, and download it all at once.",
      icon: "list",
      action: { label: "Open Settings", to: "settings" },
      platforms: ["ios"],
    },
  ],
} satisfies WhatsNewEntry;
