// Shared by every page that writes its own link preview (Open Graph / X card). A page's
// openGraph replaces the root layout's instead of merging with it, so these go in each time.
export const SITE_OPEN_GRAPH = { type: "website", siteName: "Book Worms", locale: "en_US" } as const;

const BOOK_PATH = /^\/books\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/?$/i;

/** The book a shared link opens, or null for any other address. */
export function bookIdFromPath(pathname: string): string | null {
  return BOOK_PATH.exec(pathname)?.[1].toLowerCase() ?? null;
}

/** "Mara Ellison", "A. Reed and J. Hale", "A and others"; nothing when nobody is named. */
export function bookPreviewAuthors(authors: readonly string[]): string {
  const names = authors.filter(Boolean);
  return names.length <= 2 ? names.join(" and ") : `${names[0]} and others`;
}

/** What a chat calls the link's card. iMessage shows only this under the picture. */
export const bookCardTitle = (title: string) => `${title} on Book Worms`;
