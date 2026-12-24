import Link from "next/link";
import { Stars } from "@/components/star-rating";
import { MorphCover } from "@/components/cover-morph";
import { ProgressBar } from "@/components/ui/progress";
import { describeProgress } from "@/domain/progress";
import { describeFinish, type FinishEstimate } from "@/domain/stats";
import type { BookRow, ShelfEntry } from "@/lib/data";

/** One book on a shelf: cover, title and progress. Links to the book page. */
export function ShelfItem({
  entry,
  estimate,
  today,
  caption = null,
}: {
  entry: ShelfEntry & { book: BookRow };
  /** Time left and finish date, when the caller has the reader's pace. */
  estimate?: FinishEstimate;
  today?: string;
  /** A small extra line, e.g. "#2 · 2025" inside a stack. */
  caption?: string | null;
}) {
  const finish = estimate && today ? describeFinish(estimate, today) : null;
  const { book } = entry;
  return (
    <Link href={`/books/${book.id}`} className="group flex gap-4 rounded-md py-3">
      <MorphCover bookId={book.id} title={book.title} authors={book.authors} src={book.cover_url} className="w-12" />
      <span className="flex min-w-0 flex-1 flex-col gap-1.5">
        <span className="truncate font-medium group-hover:text-accent">{book.title}</span>
        <span className="truncate text-sm text-ink-muted">{book.authors.join(", ")}</span>
        {caption && <span className="text-xs text-ink-faint">{caption}</span>}
        {entry.status === "reading" && (
          <span className="flex items-center gap-3">
            <ProgressBar value={entry.progress_percent} label={`${book.title} progress`} className="max-w-48" />
            <span className="shrink-0 text-xs text-ink-faint">{describeProgress(entry.format, entry.progress_percent)}</span>
          </span>
        )}
        {entry.status !== "reading" && entry.rating != null && <Stars rating={entry.rating} starClassName="size-3.5" />}
        {entry.status === "reading" && estimate && (
          <span className="truncate text-xs text-ink-muted">
            {estimate.remaining}
            {finish && ` · ${finish}`}
          </span>
        )}
      </span>
    </Link>
  );
}
