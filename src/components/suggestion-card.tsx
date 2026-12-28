import { openSuggestionAction, startReadingAction, wantToReadAction } from "@/app/(app)/shelf/discover/actions";
import { CardMenu } from "@/components/card-menu";
import { ExpandableRow } from "@/components/expandable-row";
import { NewDot, SuggestionActions } from "@/components/suggestion-menu";
import { BookCover } from "@/components/ui/book-cover";
import { PendingButton } from "@/components/ui/pending-button";
import { buttonClasses } from "@/components/ui/button";
import type { OutsideRating, RowId, Suggestion, SuggestionRow } from "@/domain/discovery";
import { LIBRARY_STATUS_LABELS } from "@/domain/search";
import { formatCount } from "@/domain/words";
import { cn } from "@/lib/cn";
import type { OpenRound } from "@/lib/discovery";

/** "4.2★ · 1,203 ratings on Open Library" */
export function RatingChip({ rating, className }: { rating: OutsideRating; className?: string }) {
  const source = rating.source === "Book Worms" ? "friends" : rating.source;
  return (
    <span
      className={cn("inline-flex items-center gap-1 text-xs text-ink-muted", className)}
      title={`${rating.average} out of 5 from ${formatCount(rating.count)} ratings on ${rating.source}`}
    >
      <span className="font-semibold text-ink">{rating.average.toFixed(1)}★</span>
      <span>
        · {formatCount(rating.count)} {source === "friends" ? "friends" : `on ${source}`}
      </span>
    </span>
  );
}

function BookFields({ item }: { item: Suggestion }) {
  return (
    <>
      {item.bookId && <input type="hidden" name="bookId" value={item.bookId} />}
      {item.clubId && <input type="hidden" name="clubId" value={item.clubId} />}
      <input type="hidden" name="candidate" value={JSON.stringify(item.candidate)} />
    </>
  );
}

/** The ⋯ menu's label and contents for a card. */
function Actions({ item, rounds }: { item: Suggestion; rounds: OpenRound[] }) {
  return (
    <CardMenu label={`More options for ${item.candidate.title}`}>
      <SuggestionActions item={item} rounds={rounds} />
    </CardMenu>
  );
}

/** "+" on the cover: Want to read (or Start reading for a book already on the list). */
function QuickAdd({ item }: { item: Suggestion }) {
  const c = item.candidate;
  const round =
    "grid size-8 place-items-center rounded-full bg-bg/70 text-ink ring-1 ring-white/25 backdrop-blur-sm transition-colors hover:bg-primary hover:text-primary-ink";
  // On a page that shows the reader's own books too: past "want to read" there's nothing to add.
  if (item.shelf && !item.onShelf) {
    return (
      <span className="block rounded-full bg-bg/70 px-2.5 py-1 text-xs font-semibold text-ink ring-1 ring-white/25 backdrop-blur-sm">
        {LIBRARY_STATUS_LABELS[item.shelf]}
      </span>
    );
  }
  if (item.onShelf && item.bookId) {
    return (
      <form action={startReadingAction}>
        <input type="hidden" name="bookId" value={item.bookId} />
        <PendingButton type="submit" aria-label={`Start reading ${c.title}`} title="Start reading" className={round}>
          <span aria-hidden="true" className="text-xs">
            ▶
          </span>
        </PendingButton>
      </form>
    );
  }
  return (
    <form action={wantToReadAction}>
      <BookFields item={item} />
      <PendingButton type="submit" aria-label={`Want to read ${c.title}`} title="Want to read" className={round}>
        <span aria-hidden="true" className="text-lg leading-none">
          +
        </span>
      </PendingButton>
    </form>
  );
}

/**
 * One suggestion: the cover (tap to open, + for Want to read, ⋯ or right-click for the rest),
 * its title and one line on why it's here.
 */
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
  const meta = [
    item.rating ? `${item.rating.average.toFixed(1)}★` : null,
    item.pages ? `${item.pages} pages` : null,
  ].filter(Boolean);
  return (
    <article className={cn("flex shrink-0 snap-start flex-col gap-1.5", className ?? "w-36 sm:w-40")}>
      <div className="relative">
        <form action={openSuggestionAction}>
          <BookFields item={item} />
          <button type="submit" className="group relative block w-full text-left" aria-label={`Open ${c.title}`}>
            <BookCover
              title={c.title}
              authors={c.authors}
              src={c.coverUrl}
              className="w-full transition-transform group-hover:-translate-y-1"
            />
          </button>
        </form>
        {!item.whole && <NewDot itemKey={item.key} />}
        <div className="absolute top-2 right-2">
          <QuickAdd item={item} />
        </div>
        <div className="absolute right-2 bottom-2">
          <Actions item={item} rounds={rounds} />
        </div>
      </div>
      <div className="flex flex-col gap-0.5 pt-0.5">
        <h3 className="line-clamp-2 font-display text-[15px] leading-snug font-semibold text-ink">{c.title}</h3>
        {c.authors.length > 0 && <p className="truncate text-xs text-ink-muted">{c.authors.join(", ")}</p>}
      </div>
      {item.reason && <p className={cn(!item.whole && "line-clamp-2", "text-xs font-semibold", item.runnerUp ? "text-ink-muted" : "text-accent")}>{item.reason}</p>}
      {item.social && <p className="line-clamp-2 text-xs text-ink-muted">{item.social}</p>}
      {meta.length > 0 && <p className="text-xs text-ink-faint">{meta.join(" · ")}</p>}
    </article>
  );
}

/** One of Claude's picks (or a friend's favourite), large, with room for the whole reason. */
export function FeaturedCard({
  item,
  eyebrow,
  rounds = [],
}: {
  item: Suggestion;
  eyebrow: string;
  rounds?: OpenRound[];
}) {
  const c = item.candidate;
  return (
    <article className="glass relative flex w-full shrink-0 snap-center gap-4 rounded-3xl p-4">
      <form action={openSuggestionAction} className="w-24 shrink-0 sm:w-28">
        <BookFields item={item} />
        <button type="submit" className="block w-full" aria-label={`Open ${c.title}`}>
          <BookCover title={c.title} authors={c.authors} src={c.coverUrl} className="w-full" />
        </button>
      </form>
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <p className="text-[11px] font-semibold tracking-wider text-accent uppercase">{eyebrow}</p>
        <h3 className="font-display text-xl leading-tight font-semibold text-ink">{c.title}</h3>
        <p className="truncate text-xs text-ink-faint">
          {[
            c.authors.join(", "),
            item.rating ? `${item.rating.average.toFixed(1)}★` : null,
            item.pages ? `${item.pages} pages` : null,
          ]
            .filter(Boolean)
            .join(" · ")}
        </p>
        <p className="mt-1 text-sm leading-snug text-ink">{item.reason}</p>
        {item.social && <p className="text-xs text-ink-muted">{item.social}</p>}
        <div className="mt-auto flex items-center gap-2 pt-2">
          {item.onShelf && item.bookId ? (
            <form action={startReadingAction}>
              <input type="hidden" name="bookId" value={item.bookId} />
              <PendingButton type="submit" className={buttonClasses({ size: "sm" })}>
                Start reading
              </PendingButton>
            </form>
          ) : (
            <form action={wantToReadAction}>
              <BookFields item={item} />
              <PendingButton type="submit" className={buttonClasses({ size: "sm" })}>
                Want to read
              </PendingButton>
            </form>
          )}
          <Actions item={item} rounds={rounds} />
        </div>
      </div>
    </article>
  );
}

/** Big cards to swipe through at the top; the rest of a long row would be a chore. */
const FEATURED_LIMIT = 10;

/** The large cards you swipe through: "Picked for you" leads Discover. */
export function FeaturedRow({ row, rounds = [] }: { row: SuggestionRow; rounds?: OpenRound[] }) {
  const id = `row-${row.id}-featured`;
  const items = row.items.slice(0, FEATURED_LIMIT);
  const n = items.length;
  return (
    <section aria-labelledby={id} className="flex min-w-0 flex-col gap-2">
      <h2 id={id} className="sr-only">
        {row.title}
      </h2>
      <div className="flex snap-x snap-mandatory gap-3 overflow-x-auto pb-2 [scrollbar-width:none]">
        {items.map((item, i) => (
          <FeaturedCard
            key={item.key}
            item={item}
            rounds={rounds}
            eyebrow={n > 1 ? `${row.title} · ${i + 1} of ${n}` : row.title}
          />
        ))}
      </div>
      {row.note && <p className="text-xs text-ink-faint">{row.note}</p>}
    </section>
  );
}

/** How many cards a row shows before "See all". */
export const ROW_PREVIEW = 8;

/** Rows that are a taste of a page of their own. */
const MORE: Partial<Record<RowId, { href: string; label: string }>> = {
  awards: { href: "/shelf/discover/awards", label: "All awards" },
};

export function SuggestionRowView({ row, rounds = [] }: { row: SuggestionRow; rounds?: OpenRound[] }) {
  // By the title: a page can hold several rows of one kind ("Jonah wants to read").
  const id = `row-${row.id}-${row.title.toLowerCase().replace(/[^a-z0-9]+/g, "-")}`;
  return (
    <ExpandableRow id={id} title={row.title} note={row.note} count={row.items.length} preview={ROW_PREVIEW} more={MORE[row.id]}>
      {row.items.map((item) => (
        <SuggestionCard key={item.key} item={item} rounds={rounds} />
      ))}
    </ExpandableRow>
  );
}
