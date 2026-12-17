/** Who runs Book Worms and answers for people's data (named on Privacy and Terms). */
export const OPERATOR_NAME = "Connor Aleksandrowicz";

/** Where people reach the humans behind Book Worms (shown on Support, Terms, Privacy and in Settings). */
export const SUPPORT_EMAIL = "support@bookworms.live";

/** Where the book information comes from. Shown on /support and in Settings → About (web and iPhone). */
export const DATA_CREDITS = [
  { name: "Open Library", url: "https://openlibrary.org", what: "book details and covers" },
  { name: "Google Books", url: "https://books.google.com", what: "book details, covers and reader ratings" },
  { name: "Hardcover", url: "https://hardcover.app", what: "book details, covers, series and imports" },
  { name: "Metron", url: "https://metron.cloud", what: "comic series and issues" },
  { name: "Grand Comics Database", url: "https://www.comics.org", what: "which issues a collected edition reprints" },
  { name: "Audnexus", url: "https://audnex.us", what: "audiobook chapter times" },
] as const;

/** Book Worms on the App Store (iPhone). The short link opens the listing in any country. */
export const APP_STORE_ID = "6845326440";
export const APP_STORE_URL = `https://apps.apple.com/app/id${APP_STORE_ID}`;

/**
 * Safari's Smart App Banner on iPhone (`apple-itunes-app`). `path` is the page to open in the
 * app when it's installed: the app routes bookworms.live links it knows (/join, /books).
 */
export function appStoreBanner(path?: string): { appId: string; appArgument?: string } {
  return path ? { appId: APP_STORE_ID, appArgument: `https://bookworms.live${path}` } : { appId: APP_STORE_ID };
}
