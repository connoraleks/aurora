import Link from "next/link";
import { MorphCover } from "@/components/cover-morph";
import { cn } from "@/lib/cn";
import { BookMenu } from "@/components/book-menu";

/**
 * A book's cover that opens its page, beside a title that links there too. Screen readers and
 * the Tab key skip it, so the book isn't announced or stopped at twice.
 */
export function BookCoverLink({
  book,
  className,
}: {
  book: { id: string; title: string; authors: string[]; cover_url: string | null };
  className?: string;
}) {
  return (
    // Right-click or hold it for the book's menu, as on any cover.
    <BookMenu bookId={book.id} title={book.title} compact className="shrink-0">
      <Link href={`/books/${book.id}`} className="block" tabIndex={-1} aria-hidden>
        <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className={className} />
      </Link>
    </BookMenu>
  );
}

/**
 * A book's name as a heading that opens its page. The chevron follows the last word, so it
 * reads as something to tap (the iPhone app's BookTitleLink).
 */
export function BookTitleLink({ book, className }: { book: { id: string; title: string }; className?: string }) {
  return (
    <Link href={`/books/${book.id}`} className={cn("font-display font-semibold hover:text-accent", className)}>
      {book.title}
      {/* The no-break space keeps the chevron on the last word's line. */}
      {"\u00a0"}
      <svg
        aria-hidden
        viewBox="0 0 20 20"
        className="-mt-0.5 inline size-4 align-middle text-ink-faint"
        fill="none"
        stroke="currentColor"
        strokeWidth="2.5"
      >
        <path d="m8 5 5 5-5 5" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </Link>
  );
}
