// Shared by every page that writes its own link preview (Open Graph / X card). A page's
// openGraph replaces the root layout's instead of merging with it, so these go in each time.
export const SITE_OPEN_GRAPH = { type: "website", siteName: "Book Worms", locale: "en_US" } as const;

const BOOK_ID = /^\/books\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\/?$/i;

/** The book id when a sign-in redirect is headed for a book page, so its preview can name the book. */
export function bookIdFromNext(next: string): string | null {
  return BOOK_ID.exec(next.split(/[?#]/)[0])?.[1] ?? null;
}

/** "The Lantern Keeper by Mara Ellison", or just the title. */
export function bookPreviewTitle(title: string, authors: string[]): string {
  const names = authors.filter(Boolean);
  if (names.length === 0) return title;
  const by = names.length <= 2 ? names.join(" and ") : `${names[0]} and others`;
  return `${title} by ${by}`;
}
