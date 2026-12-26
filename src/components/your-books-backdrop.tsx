import { CoverBackdrop } from "@/components/cover-backdrop";
import { washStops } from "@/domain/app-theme";
import { byRecentActivity } from "@/domain/bookcase";
import { getMyShelf } from "@/lib/data";
import { getMyAppCovers, getMyAppTheme } from "@/lib/profile-space";

/**
 * The cover glow of a screen about you (Home, Library, Social), from the books you're reading or
 * your clubs' books. Only with the app's own look: a theme across your app is one background on every
 * screen, its color and your theme book's glow, which the app's layout draws. A book's or a club's
 * own page uses CoverBackdrop itself.
 */
export async function YourBooksBackdrop({ books }: { books: { title: string; cover_url: string | null }[] }) {
  if (!books[0]) return null;
  const [theme, covers] = await Promise.all([getMyAppTheme(), getMyAppCovers()]);
  if (covers.length > 0 || (theme && washStops(theme))) return null;
  return <CoverBackdrop book={books[0]} shelf={books.slice(1)} />;
}

/**
 * Home and Library: the book you're reading (the one Home leads with), then the others you're
 * reading and what's up next. Reading nothing, the app's own glow stays. CurrentReadsBackdrop on
 * the iPhone.
 */
export async function CurrentReadsBackdrop() {
  const shelf = await getMyShelf();
  const reading = byRecentActivity(shelf.filter((e) => e.status === "reading"));
  if (!reading[0]) return null;
  const upNext = shelf.filter((e) => e.status === "want_to_read").slice(0, 6);
  return <YourBooksBackdrop books={[...reading, ...upNext].map((e) => e.book)} />;
}
