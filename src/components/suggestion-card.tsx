import { openSuggestionAction, startReadingAction, wantToReadAction } from "@/app/(app)/shelf/discover/actions";
import { NewDot, SuggestionMenu } from "@/components/suggestion-menu";
import { BookCover } from "@/components/ui/book-cover";
import { PendingButton } from "@/components/ui/pending-button";
import { buttonClasses } from "@/components/ui/button";
import type { OutsideRating, Suggestion, SuggestionRow } from "@/domain/discovery";
import { cn } from "@/lib/cn";
import type { OpenRound } from "@/lib/discovery";

/** "4.2★ · 1,203 ratings on Open Library" */
export function RatingChip({ rating, className }: { rating: OutsideRating; className?: string }) {
  const source = rating.source === "Book Worms" ? "friends" : rating.source;
  return (
    <span
      className={cn("inline-flex items-center gap-1 text-xs text-ink-muted", className)}
      title={`${rating.average} out of 5 from ${rating.count.toLocaleString()} ratings on ${rating.source}`}
    >
      <span className="font-semibold text-ink">{rating.average.toFixed(1)}★</span>
      <span>
        · {rating.count.toLocaleString()} {source === "friends" ? "friends" : `on ${source}`}
      </span>
    </span>
  );
}

function BookFields({ item }: { item: Suggestion }) {
  return (
    <>
      {item.bookId && <input type="hidden" name="bookId" value={item.bookId} />}
      <input type="hidden" name="candidate" value={JSON.stringify(item.candidate)} />
    </>
  );
}

/** One suggestion: cover, why it's here, friends who want or loved it, its rating, and what to do. */
export function SuggestionCard({
  item,
  rounds = [],
  className,
}: {
  item: Suggestion;
  rounds?: OpenRound[];
  className?: string;
}) {
  const c = item.candidate;
  return (
    <article className={cn("flex shrink-0 snap-start flex-col gap-2", className ?? "w-40 sm:w-44")}>
      <form action={openSuggestionAction}>
        <BookFields item={item} />
        <button type="submit" className="group relative block w-full text-left" aria-label={`Open ${c.title}`}>
          <BookCover
            title={c.title}
            authors={c.authors}
            src={c.coverUrl}
            className="w-full transition-transform group-hover:-translate-y-1"
          />
          <NewDot itemKey={item.key} />
        </button>
      </form>
      <div className="flex flex-col gap-0.5">
        <h3 className="line-clamp-2 font-display text-base leading-snug font-semibold text-ink">{c.title}</h3>
        {c.authors.length > 0 && <p className="truncate text-sm text-ink-muted">{c.authors.join(", ")}</p>}
      </div>
      <p className="text-xs font-medium text-accent">{item.reason}</p>
      {item.social && <p className="text-xs text-ink-muted">{item.social}</p>}
      {item.rating && <RatingChip rating={item.rating} />}
      {(item.pages || item.moods.length > 0) && (
        <p className="text-xs text-ink-faint">
          {[item.pages ? `${item.pages} pages` : null, ...item.moods].filter(Boolean).join(" · ")}
        </p>
      )}
      <div className="mt-auto flex flex-col items-stretch gap-1 pt-1">
        {item.onShelf && item.bookId ? (
          <form action={startReadingAction} className="flex">
            <input type="hidden" name="bookId" value={item.bookId} />
            <PendingButton type="submit" className={buttonClasses({ size: "sm", className: "w-full" })}>
              Start reading
            </PendingButton>
          </form>
        ) : (
          <form action={wantToReadAction} className="flex">
            <BookFields item={item} />
            <PendingButton type="submit" className={buttonClasses({ size: "sm", className: "w-full" })}>
              Want to read
            </PendingButton>
          </form>
        )}
        <SuggestionMenu item={item} rounds={rounds} />
      </div>
    </article>
  );
}

export function SuggestionRowView({ row, rounds = [] }: { row: SuggestionRow; rounds?: OpenRound[] }) {
  const id = `row-${row.id}-${row.title.length}`;
  return (
    <section aria-labelledby={id} className="flex flex-col gap-3">
      <div className="flex flex-col gap-0.5">
        <h2 id={id} className="font-display text-xl font-semibold text-ink">
          {row.title}
        </h2>
        {row.note && <p className="text-sm text-ink-faint">{row.note}</p>}
      </div>
      <div className="-mx-4 flex snap-x scroll-px-4 gap-4 overflow-x-auto px-4 pb-2 [scrollbar-width:thin]">
        {row.items.map((item) => (
          <SuggestionCard
            key={item.key}
            item={item}
            rounds={rounds}
            // Claude's picks carry a full sentence on why, so their cards are a little wider.
            className={row.id === "picked" ? "w-48 sm:w-52" : undefined}
          />
        ))}
      </div>
    </section>
  );
}
