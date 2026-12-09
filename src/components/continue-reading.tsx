import Link from "next/link";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { ProgressBar } from "@/components/ui/progress";
import { describeProgress } from "@/domain/progress";
import { describeFinish, type FinishEstimate } from "@/domain/stats";
import type { BookRow, ShelfEntry } from "@/lib/data";

/** Home's hero: the book you're most recently into, big, with a way back in. */
export function ContinueReading({
  entry,
  othersReading,
  estimate,
  today,
}: {
  entry: ShelfEntry & { book: BookRow };
  othersReading: number;
  estimate?: FinishEstimate;
  today?: string;
}) {
  const finish = estimate && today ? describeFinish(estimate, today) : null;
  return (
    <section aria-label="Continue reading" className="glass relative overflow-hidden rounded-2xl p-6 sm:p-7">
      <div aria-hidden className="absolute inset-0 bg-[linear-gradient(120deg,var(--accent-soft),transparent_65%)]" />
      <div className="relative flex gap-5 sm:gap-7">
        <Link href={`/books/${entry.book.id}`} className="shrink-0">
          <BookCover
            title={entry.book.title}
            authors={entry.book.authors}
            src={entry.book.cover_url}
            className="w-24 sm:w-40"
          />
        </Link>
        <div className="flex min-w-0 flex-1 flex-col">
          <p className="text-xs font-semibold tracking-[0.2em] text-accent uppercase">Continue reading</p>
          <h2 className="mt-2 font-display text-2xl leading-tight font-semibold break-words text-balance sm:text-3xl">
            <Link href={`/books/${entry.book.id}`} className="hover:text-accent">
              {entry.book.title}
            </Link>
          </h2>
          <p className="mt-1 truncate text-ink-muted">{entry.book.authors.join(", ")}</p>
          <div className="mt-auto pt-6">
            <div className="mb-2 flex justify-between gap-4 text-sm text-ink-muted">
              <span>{describeProgress(entry.format, entry.progress_percent)}</span>
              {estimate && (
                <span className="truncate text-right">
                  {estimate.remaining}
                  {finish && <span className="hidden sm:inline"> · {finish}</span>}
                </span>
              )}
            </div>
            <ProgressBar value={entry.progress_percent} label={`${entry.book.title} progress`} />
            <div className="mt-5 flex flex-wrap gap-2">
              <ButtonLink href={`/books/${entry.book.id}#log`}>Log progress</ButtonLink>
              {othersReading > 0 && (
                <ButtonLink href="/shelf" variant="secondary">
                  {othersReading} more on the go
                </ButtonLink>
              )}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
