import { CoverBackdrop } from "@/components/cover-backdrop";
import { byRecentActivity } from "@/domain/bookcase";
import { getMyShelf } from "@/lib/data";
import { getMyAppCovers } from "@/lib/profile-space";

/**
 * The cover glow of a screen about you (Home, Library, Social), from the books you're reading or
 * your clubs' books. With a "Book cover" theme across your app it draws nothing: the app's layout
 * already glows with your theme book. A book's or a club's own page uses CoverBackdrop itself.
 */
export async function YourBooksBackdrop({ books }: { books: { title: string; cover_url: string | null }[] }) {
  if (!books[0] || (await getMyAppCovers()).length > 0) return null;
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
