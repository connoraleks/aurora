import Link from "next/link";
import { CoverTint } from "@/components/cover-backdrop";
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
    // Sized by its own width, not the screen's: on an unfolded phone it sits in a narrow column
    // beside "This week", where the cover stays small and the progress runs full width below.
    <section aria-label="Continue reading" className="glass @container relative overflow-hidden rounded-2xl p-6 @md:p-7">
      <CoverTint book={entry.book} />
      <div className="relative grid grid-cols-[auto_minmax(0,1fr)] gap-x-5 gap-y-5 @md:grid-rows-[auto_1fr] @md:gap-x-7">
        <Link href={`/books/${entry.book.id}`} className="self-start @md:row-span-2">
          <BookCover
            title={entry.book.title}
            authors={entry.book.authors}
            src={entry.book.cover_url}
            className="w-24 @md:w-40"
            priority
          />
        </Link>
        <div className="flex min-w-0 flex-col">
          <p className="text-xs font-semibold tracking-[0.2em] text-accent uppercase">Continue reading</p>
          <h2 className="mt-2 font-display text-xl leading-tight font-semibold break-words text-balance @xs:text-2xl @md:text-3xl">
            <Link href={`/books/${entry.book.id}`} className="hover:text-accent">
              {entry.book.title}
            </Link>
          </h2>
          <p className="mt-1 truncate text-ink-muted">{entry.book.authors.join(", ")}</p>
        </div>
        <div className="col-span-2 min-w-0 @md:col-span-1 @md:col-start-2 @md:self-end">
          <div className="mb-2 flex justify-between gap-4 text-sm text-ink-muted">
            <span>{describeProgress(entry.format, entry.progress_percent)}</span>
            {estimate && (
              <span className="truncate text-right">
                {estimate.remaining}
                {finish && <span className="hidden @md:inline"> · {finish}</span>}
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
    </section>
  );
}
