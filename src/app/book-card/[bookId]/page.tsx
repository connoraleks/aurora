import type { Metadata } from "next";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { Wordmark } from "@/components/brand";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { JoinBookWorms } from "@/components/make-your-own";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { inviteDevice } from "@/domain/invites";
import { appStoreBanner } from "@/domain/site";
import { APP_CARD_SIZE } from "@/lib/app-card";
import { getLinkedBook } from "@/lib/book-link";
import { SITE_OPEN_GRAPH, bookCardTitle, bookPreviewAuthors } from "@/lib/link-preview";
import { getViewer } from "@/lib/supabase/server";

/**
 * What someone without an account sees at /books/<id> (src/proxy.ts sends them here; the address
 * bar keeps the book's own address). That link goes out with a shared quote and the other book
 * pictures, so this page and its preview are how the people who get one join.
 */

const pathOf = (bookId: string) => `/books/${bookId}`;

export async function generateMetadata({ params }: PageProps<"/book-card/[bookId]">): Promise<Metadata> {
  const book = await getLinkedBook((await params).bookId);
  // Meant for the people it's sent to, not for search results.
  const robots = { index: false, follow: false };
  if (!book) return { title: "Shared book", robots };
  const title = bookCardTitle(book.title);
  const description = "Join to keep track of your books in print, ebook or audiobook and read along with friends.";
  const images = [{ url: `/book-card/${book.id}/picture`, ...APP_CARD_SIZE, alt: `Book Worms, beside the cover of ${book.title}` }];
  return {
    title: { absolute: title },
    description,
    robots,
    alternates: { canonical: pathOf(book.id) },
    // With the app installed, Safari's banner opens the book in it.
    itunes: appStoreBanner(pathOf(book.id)),
    openGraph: { ...SITE_OPEN_GRAPH, title, description, url: pathOf(book.id), images },
    twitter: { card: "summary_large_image", title, description, images },
  };
}

export default async function SharedBookPage({ params }: PageProps<"/book-card/[bookId]">) {
  const { bookId } = await params;
  const [viewer, book, headerList] = await Promise.all([getViewer(), getLinkedBook(bookId), headers()]);
  // Signed in, the book's full page is the better one.
  if (viewer) redirect(book ? pathOf(book.id) : "/home");
  const authors = book && bookPreviewAuthors(book.authors);
  const next = book ? pathOf(book.id) : undefined;

  return (
    <div className="mx-auto flex min-h-dvh max-w-2xl flex-col gap-8 px-5 py-6">
      {book && <CoverBackdrop book={{ title: book.title, cover_url: book.coverUrl }} />}
      <header className="flex items-center justify-between gap-4">
        <Wordmark />
        <ButtonLink href={next ? `/sign-in?next=${encodeURIComponent(next)}` : "/sign-in"} variant="secondary" size="sm">
          Sign in
        </ButtonLink>
      </header>
      <main id="main" tabIndex={-1} className="flex flex-1 flex-col justify-center gap-8 pb-10">
        {book ? (
          <section aria-labelledby="shared-book" className="flex items-center gap-5 sm:gap-7">
            <BookCover title={book.title} authors={book.authors} src={book.coverUrl} priority className="w-28 sm:w-36" />
            <div className="flex min-w-0 flex-col gap-2">
              <h1 id="shared-book" className="font-display text-3xl font-semibold tracking-tight text-balance break-words sm:text-4xl">
                {book.title}
              </h1>
              {authors && <p className="text-lg text-ink-muted">{authors}</p>}
            </div>
          </section>
        ) : (
          <div className="flex flex-col gap-1.5">
            <h1 className="font-display text-3xl font-semibold tracking-tight">This book isn&apos;t here</h1>
            <p className="text-ink-muted">Check the link for a typo, or look for the book once you&apos;ve joined.</p>
          </div>
        )}
        <JoinBookWorms device={inviteDevice(headerList.get("user-agent"))} title={book ? "Shared from Book Worms" : "Join Book Worms"} next={next} appFirst>
          Keep track of what you read in print, ebook or audiobook, save the lines you love, and read along with friends. It&apos;s free.
        </JoinBookWorms>
      </main>
    </div>
  );
}
