import Link from "next/link";
import type { ReactNode } from "react";
import { BookMenu } from "@/components/book-menu";
import { BookCover } from "@/components/ui/book-cover";
import { displayText } from "@/domain/moderation";
import { shelfMark, type ShelfBook } from "@/domain/shelves";
import { firstName } from "@/domain/words";
import { cn } from "@/lib/cn";

/**
 * One book on a shelf's page, wherever the shelf shows: its number on a numbered shelf, the
 * cover, title, author, the owner's note and who suggested it. `trailing` is what stands at
 * its right edge (your mark, Add, the owner's grip); `under` goes below the note (the owner's
 * Edit). `linked` is false for someone without an account, who has no book page to open.
 * Same as ShelfBookRow in the iPhone app.
 */
export function ShelfBookRow({
  entry,
  number,
  linked = true,
  filterProfanity = true,
  trailing,
  under,
}: {
  entry: ShelfBook;
  /** Its place, on a numbered shelf. */
  number?: number;
  linked?: boolean;
  filterProfanity?: boolean;
  trailing?: ReactNode;
  under?: ReactNode;
}) {
  const { book } = entry;
  const cover = <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-10" />;
  return (
    <>
      {number !== undefined && (
        <span aria-hidden className="w-6 shrink-0 pt-0.5 text-center font-display text-xl leading-none text-accent tabular-nums">
          {number}
        </span>
      )}
      {linked ? (
        <BookMenu bookId={book.id} title={book.title} compact className="shrink-0">
          <Link href={`/books/${book.id}`} className="block" tabIndex={-1} aria-hidden>
            {cover}
          </Link>
        </BookMenu>
      ) : (
        <span className="shrink-0">{cover}</span>
      )}
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        {number !== undefined && <span className="sr-only">Number {number}.</span>}
        {linked ? (
          <Link href={`/books/${book.id}`} className="font-semibold break-words text-ink hover:text-accent">
            {book.title}
          </Link>
        ) : (
          <span className="font-semibold break-words text-ink">{book.title}</span>
        )}
        {book.authors.length > 0 && <span className="truncate text-sm text-ink-faint">{book.authors.join(", ")}</span>}
        {entry.note && <span className="text-sm break-words whitespace-pre-line text-ink-muted">{displayText(entry.note, filterProfanity)}</span>}
        {entry.suggested_by && <span className="text-xs text-ink-faint">Suggested by {firstName(entry.suggested_by.display_name)}</span>}
        {under}
      </span>
      {trailing && <span className="flex shrink-0 items-start">{trailing}</span>}
    </>
  );
}

/** Where a book of somebody else's shelf stands in your own library: "Read", "Reading, 41%", "On your list". */
export function ShelfMark({ mine }: { mine: NonNullable<ShelfBook["mine"]> }) {
  const read = mine.status === "finished";
  return (
    <span className={cn("inline-flex items-center gap-1 pt-0.5 text-xs", read ? "font-semibold text-accent" : mine.status === "reading" ? "font-semibold text-ink-muted" : "text-ink-faint")}>
      {read && (
        <svg aria-hidden viewBox="0 0 20 20" className="size-3.5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
          <path d="m4.5 10.5 3.5 3.5 7.5-8" />
        </svg>
      )}
      {shelfMark(mine)}
    </span>
  );
}
