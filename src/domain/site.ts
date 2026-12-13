/** Where people reach the humans behind Book Worms (shown on Support, Terms, Privacy and in Settings). */
export const SUPPORT_EMAIL = "support@bookworms.live";

/** Where the book information comes from. Shown on /support and in Settings → About (web and iPhone). */
export const DATA_CREDITS = [
  { name: "Open Library", url: "https://openlibrary.org", what: "book details and covers" },
  { name: "Google Books", url: "https://books.google.com", what: "book details, covers and reader ratings" },
  { name: "Hardcover", url: "https://hardcover.app", what: "book details, covers, series and imports" },
  { name: "Metron", url: "https://metron.cloud", what: "comic series and issues" },
  { name: "Audnexus", url: "https://audnex.us", what: "audiobook chapter times" },
] as const;
