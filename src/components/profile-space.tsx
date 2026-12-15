import Link from "next/link";
import type { ReactNode } from "react";
import { BookCover } from "@/components/ui/book-cover";
import { displayText } from "@/domain/moderation";
import { statusAge, type PageTheme, type ProfileSpace } from "@/domain/profile-space";
import { cn } from "@/lib/cn";

/** The classes that carry a page's theme to everything inside it. */
export function themeClasses(theme: PageTheme): string {
  return `page-backdrop-${theme.backdrop} page-accent-${theme.accent} page-font-${theme.font}`;
}

/** The profile's header on its themed backdrop. */
export function ThemedHeader({ children }: { children: ReactNode }) {
  return (
    <header className="relative isolate overflow-hidden rounded-[28px] border border-line p-5 sm:p-7">
      <div aria-hidden className="bg-page-backdrop absolute inset-0 -z-10" style={{ opacity: "var(--backdrop-opacity)" }} />
      <div aria-hidden className="absolute inset-0 -z-10 bg-gradient-to-t from-bg/80 via-bg/30 to-transparent" />
      {children}
    </header>
  );
}

/** Section title in the page's heading font, with a short rule in its accent. */
export function PageHeading({ id, children, className }: { id?: string; children: ReactNode; className?: string }) {
  return (
    <h2 id={id} className={cn("font-page flex items-center gap-3 text-3xl font-semibold tracking-tight", className)}>
      <span aria-hidden className="bg-page-accent h-6 w-1.5 shrink-0 rounded-full" />
      {children}
    </h2>
  );
}

/** "Ch. 32, do not talk to me" under the name, like an away message. */
export function StatusLine({ status, filterProfanity }: { status: NonNullable<ProfileSpace["status"]>; filterProfanity: boolean }) {
  return (
    <p className="flex flex-wrap items-center gap-x-2 gap-y-1 pt-1 text-ink">
      <span aria-hidden className="bg-page-accent size-2.5 shrink-0 rounded-full" />
      <span className="italic">{displayText(status.text, filterProfanity)}</span>
      <span className="text-xs text-ink-faint">{statusAge(status)}</span>
    </p>
  );
}

/** Up to eight favorite books, in the owner's order. */
export function TopEight({ books, isMe, firstName }: { books: ProfileSpace["top_books"]; isMe: boolean; firstName: string }) {
  if (books.length === 0 && !isMe) return null;
  return (
    <section aria-labelledby="top8-title" className="flex flex-col gap-4">
      <div className="flex items-baseline justify-between gap-3">
        <PageHeading id="top8-title">{isMe ? "Your Top 8" : `${firstName}'s Top 8`}</PageHeading>
        {isMe && (
          <Link href="/profile/customize#top8" className="tap-target text-sm font-medium text-ink underline-offset-2 hover:underline">
            {books.length ? "Change" : "Pick your Top 8"}
          </Link>
        )}
      </div>
      {books.length === 0 ? (
        <p className="glass rounded-2xl p-5 text-sm text-ink-muted">
          Your eight all-time favorite books, in your order, right at the top of your page.{" "}
          <Link href="/profile/customize#top8" className="font-medium text-ink underline-offset-2 hover:underline">
            Pick them
          </Link>
        </p>
      ) : (
        <ol className="grid grid-cols-4 gap-3 sm:grid-cols-8">
          {books.map((b, i) => (
            <li key={b.id} className="relative">
              <Link href={`/books/${b.id}`} className="block rounded-[6px]" title={b.title}>
                <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-full" />
              </Link>
              <span
                aria-hidden
                className="bg-page-accent absolute -left-1.5 -top-1.5 flex size-6 items-center justify-center rounded-full text-xs font-bold text-[color:var(--stamp-ink)] shadow-md"
              >
                {i + 1}
              </span>
              <span className="sr-only">Number {i + 1}: {b.title}</span>
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}

/** The theme book: one cover shown big, with the owner's line about it. */
export function ThemeBook({
  book,
  isMe,
  filterProfanity,
}: {
  book: NonNullable<ProfileSpace["theme_book"]>;
  isMe: boolean;
  filterProfanity: boolean;
}) {
  return (
    <section aria-labelledby="theme-book-title" className="glass flex items-center gap-5 rounded-[28px] p-5">
      <Link href={`/books/${book.id}`} className="shrink-0 rounded-[6px]">
        <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-24 sm:w-28" />
      </Link>
      <div className="flex min-w-0 flex-col gap-1.5">
        <p id="theme-book-title" className="text-page-accent text-xs font-semibold uppercase tracking-wider">
          Theme book
        </p>
        <Link href={`/books/${book.id}`} className="font-page text-2xl font-semibold leading-tight text-ink hover:underline">
          {book.title}
        </Link>
        {book.authors.length > 0 && <p className="text-sm text-ink-muted">{book.authors.join(", ")}</p>}
        {book.note && <p className="pt-1 text-ink">&ldquo;{displayText(book.note, filterProfanity)}&rdquo;</p>}
        {isMe && (
          <Link href="/profile/customize#theme-book" className="pt-1 text-sm font-medium text-ink underline-offset-2 hover:underline">
            Change
          </Link>
        )}
      </div>
    </section>
  );
}
