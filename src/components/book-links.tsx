import Link from "next/link";
import { MorphCover } from "@/components/cover-morph";
import { cn } from "@/lib/cn";
import { BookMenu } from "@/components/book-menu";
import { Forward } from "@/components/ui/menu-icons";

/**
 * A book's cover that opens its page, beside a title that links there too. Screen readers and
 * the Tab key skip it, so the book isn't announced or stopped at twice.
 */
export function BookCoverLink({
  book,
  at = "",
  className,
}: {
  book: { id: string; title: string; authors: string[]; cover_url: string | null };
  /** The part of its page to open on, such as "#quotes". */
  at?: string;
  className?: string;
}) {
  return (
    // Right-click or hold it for the book's menu, as on any cover.
    <BookMenu bookId={book.id} title={book.title} compact className="shrink-0">
      <Link href={`/books/${book.id}${at}`} className="block" tabIndex={-1} aria-hidden>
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
      <Forward className="-mt-0.5 inline align-middle" />
    </Link>
  );
}
