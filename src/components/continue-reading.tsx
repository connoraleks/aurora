import Link from "next/link";
import type { ReactNode } from "react";
import { CoverTint } from "@/components/cover-backdrop";
import { MorphCover } from "@/components/cover-morph";
import { ButtonLink } from "@/components/ui/button";
import { ProgressBar } from "@/components/ui/progress";
import { describeProgress } from "@/domain/progress";
import { describeFinish, type FinishEstimate } from "@/domain/stats";
import type { BookRow, ShelfEntry } from "@/lib/data";
import { BookMenu } from "@/components/book-menu";

/** Home's hero: the book you're most recently into, big, with a way back in. */
export function ContinueReading({
  entry,
  othersReading,
  estimate,
  today,
  club,
}: {
  entry: ShelfEntry & { book: BookRow };
  othersReading: number;
  estimate?: FinishEstimate;
  today?: string;
  /** Your club, when it is on this book too (ContinueReadingClub). */
  club?: ReactNode;
}) {
  const finish = estimate && today ? describeFinish(estimate, today) : null;
  return (
    // Sized by its own width, not the screen's: on an unfolded phone it sits in a narrow column
    // beside "This week", where the cover stays small and the progress runs full width below.
    // The whole card opens the book page (a link stretched under the content); the buttons sit
    // above it and keep their own one-tap actions.
    // Right-click or hold the card for the book's menu, as on any cover.
    <BookMenu bookId={entry.book.id} title={entry.book.title} compact>
    <section
      aria-label="Continue reading"
      className="glass group @container relative overflow-hidden rounded-2xl p-card transition-colors hover:border-line-strong @md:p-7"
    >
      <CoverTint book={entry.book} />
      <Link
        href={`/books/${entry.book.id}`}
        aria-label={`Open ${entry.book.title}`}
        className="absolute inset-0 z-[1] rounded-2xl focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
      />
      <div className="pointer-events-none relative grid grid-cols-[auto_minmax(0,1fr)] gap-x-5 gap-y-5 @md:grid-rows-[auto_1fr] @md:gap-x-7">
        <div className="self-start @md:row-span-2">
          <MorphCover
            bookId={entry.book.id}
            title={entry.book.title}
            authors={entry.book.authors}
            src={entry.book.cover_url}
            className="w-24 transition-transform group-hover:-translate-y-0.5 @md:w-40"
            priority
          />
        </div>
        <div className="flex min-w-0 flex-col">
          <p className="text-xs font-semibold tracking-[0.2em] text-accent uppercase">Continue reading</p>
          <h2 className="mt-2 font-display text-xl leading-tight font-semibold break-words text-balance @xs:text-2xl @md:text-3xl">
            <span className="group-hover:text-accent">{entry.book.title}</span>
          </h2>
          <p className="mt-1 truncate text-ink-muted">{entry.book.authors.join(", ")}</p>
          {club && <div className="mt-1.5">{club}</div>}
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
          <div className="pointer-events-auto relative z-[2] mt-5 flex flex-wrap gap-2">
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
    </BookMenu>
  );
}
