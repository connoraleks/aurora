import Link from "next/link";
import { Suspense } from "react";
import { AuthorPhoto } from "@/components/author-photo";
import { PageHeading } from "@/components/profile-space";
import { ReportButton } from "@/components/report-button";
import { Stars } from "@/components/star-rating";
import { MorphCover } from "@/components/cover-morph";
import { authorHref } from "@/domain/author-search";
import { BookCover, LitBook } from "@/components/ui/book-cover";
import type { FavoriteStack, FavoriteStacks } from "@/domain/favorite-books";
import { displayText } from "@/domain/moderation";
import type { SpaceBook } from "@/domain/profile-space";
import { cn } from "@/lib/cn";
import { promptLabel, reviewExcerpt, type Favorites, type FeaturedReview, type FeaturedShelf, type PromptAnswer } from "@/domain/profile-showcase";
import { BookMenu } from "@/components/book-menu";

const eyebrow = "text-page-accent text-xs font-semibold uppercase tracking-wider";
const chip = "inline-flex rounded-full border border-line px-3 py-1 text-sm text-ink";
const change = "tap-target text-sm font-medium text-ink underline-offset-2 hover:underline";

// A series' stack: 46 px for the first cover and 28 more for each one behind it.
const STACK_WIDTH = ["w-[46px]", "w-[74px] [--stack-step:28px]", "w-[102px] [--stack-step:28px]", "w-[112px] [--stack-step:22px]"];

/** `href` makes each chip a link: an author's name opens that author's page. */
function Chips({
  label,
  names,
  filterProfanity,
  href,
}: {
  label: string;
  names: string[];
  filterProfanity: boolean;
  href?: (name: string) => string;
}) {
  if (names.length === 0) return null;
  return (
    <div className="flex flex-col gap-2 sm:flex-row sm:items-baseline sm:gap-4">
      <dt className={`${eyebrow} sm:w-20 sm:shrink-0`}>{label}</dt>
      <dd>
        <ul className="flex flex-wrap gap-2">
          {names.map((name) => (
            <li key={name}>
              {href ? (
                <Link href={href(name)} className={`${chip} tap-target hover:border-line-strong`}>
                  {displayText(name, filterProfanity)}
                </Link>
              ) : (
                <span className={chip}>{displayText(name, filterProfanity)}</span>
              )}
            </li>
          ))}
        </ul>
      </dd>
    </div>
  );
}

/** A favorite's books leaning on each other, the first in front. The name beside it says what they are. */
function CoverStack({ books, className }: { books: SpaceBook[]; className: string }) {
  return (
    <span aria-hidden className={cn("relative block", className)}>
      {books
        .map((b, i) => (
          <LitBook key={b.id} className={cn("w-(--stack-cover)", i > 0 && "absolute! bottom-0")} style={i > 0 ? { left: `calc(${i} * var(--stack-step))` } : undefined}>
            <BookCover title={b.title} authors={b.authors} src={b.cover_url} className="w-full" />
          </LitBook>
        ))
        // Last first, so each book lies over the one behind it.
        .reverse()}
    </span>
  );
}

// As tall as a stack of covers in the same space, so a row with both lines up.
const PORTRAIT = "block aspect-square w-[87%] rounded-full";

/** A favorite author's portrait, or their books when the catalog has no photo of them. */
async function AuthorPortrait({ author, portraits }: { author: FavoriteStack; portraits: Promise<Record<string, string | null>> }) {
  const src = (await portraits)[author.name];
  const books = <CoverStack books={author.books} className="[--stack-cover:58%] [--stack-step:14%]" />;
  return src ? <AuthorPhoto name="" src={src} size="fill" className={cn(PORTRAIT, "h-auto border border-line object-top")} instead={books} /> : books;
}

/**
 * Favorite authors as portraits (or a stack of the reader's own books by them), series as stacks
 * of the reader's own books, then the genres as one quiet line. A favorite with no book on the shelf (or a shelf the viewer can't see) is a name.
 */
export function FavoritesPanel({
  favorites,
  stacks,
  portraits,
  genres,
  isMe,
  seriesHref,
  filterProfanity,
}: {
  favorites: Favorites;
  /** The books behind them (favoriteStacks). */
  stacks: FavoriteStacks;
  /** The authors' photos by name (authorPortraits), on their way. */
  portraits: Promise<Record<string, string | null>>;
  genres: string[];
  isMe: boolean;
  /** Where a series' books are in the bookcase below; null when the bookcase isn't on the page. */
  seriesHref: ((key: string) => string) | null;
  filterProfanity: boolean;
}) {
  const any = favorites.authors.length + favorites.series.length + genres.length > 0;
  if (!any && !isMe) return null;
  const shown = (text: string) => displayText(text, filterProfanity);
  return (
    <section aria-labelledby="favorites-title" className="glass flex flex-col gap-4 rounded-[28px] p-card">
      <div className="flex items-baseline justify-between gap-3">
        <h2 id="favorites-title" className="font-page text-xl font-semibold tracking-tight">
          Favorites
        </h2>
        {isMe && (
          <Link href="/profile/customize#favorites" className={change}>
            {any ? "Change" : "Add favorites"}
          </Link>
        )}
      </div>
      {any ? (
        // A thin line between authors, series and genres, whichever of them there are.
        <div className="flex flex-col divide-y divide-line [&>*]:py-4 [&>:first-child]:pt-0 [&>:last-child]:pb-0">
          {stacks.authors.length > 0 && (
            <ul aria-label="Favorite authors" className="grid grid-cols-3 gap-x-3 gap-y-5 sm:grid-cols-5">
              {stacks.authors.map((a) => (
                <li key={a.name} className="min-w-0">
                  <Link href={authorHref(a.name)} className="group flex flex-col gap-2.5 rounded-lg">
                    <span aria-hidden className="block max-w-24 transition-transform duration-200 group-hover:-translate-y-0.5 sm:max-w-32">
                      <Suspense fallback={<span className={cn(PORTRAIT, "bg-accent-soft")} />}>
                        <AuthorPortrait author={a} portraits={portraits} />
                      </Suspense>
                    </span>
                    <span className="flex min-w-0 flex-col">
                      <span className="text-sm leading-tight font-semibold text-ink [overflow-wrap:anywhere] group-hover:underline">{shown(a.name)}</span>
                      <span className="text-xs text-ink-muted">{a.detail}</span>
                    </span>
                  </Link>
                </li>
              ))}
            </ul>
          )}
          {stacks.series.length > 0 && (
            <ul aria-label="Favorite series" className="grid grid-cols-1 gap-4 sm:grid-cols-2">
              {stacks.series.map((s) => {
                const body = (
                  <>
                    <CoverStack books={s.books} className={cn("shrink-0 [--stack-cover:46px]", STACK_WIDTH[s.books.length - 1])} />
                    <span className="flex min-w-0 flex-col gap-0.5">
                      <span className={eyebrow}>Series</span>
                      <span className="leading-snug font-semibold text-ink [overflow-wrap:anywhere] group-hover:underline">{shown(s.name)}</span>
                      <span className="text-xs text-ink-muted">{s.detail}</span>
                    </span>
                  </>
                );
                return (
                  <li key={s.name} className="min-w-0">
                    {seriesHref ? (
                      <Link href={seriesHref(s.key)} className="group flex items-center gap-4 rounded-lg">
                        {body}
                      </Link>
                    ) : (
                      <div className="flex items-center gap-4">{body}</div>
                    )}
                  </li>
                );
              })}
            </ul>
          )}
          {stacks.otherAuthors.length + stacks.otherSeries.length > 0 && (
            <dl className="flex flex-col gap-3">
              <Chips label={stacks.authors.length ? "Also" : "Authors"} names={stacks.otherAuthors} filterProfanity={filterProfanity} href={authorHref} />
              <Chips label="Series" names={stacks.otherSeries} filterProfanity={filterProfanity} />
            </dl>
          )}
          {genres.length > 0 && (
            <p className="text-sm text-ink-muted">
              <span className="sr-only">Favorite genres: </span>
              {genres.map(shown).join(", ")}
            </p>
          )}
        </div>
      ) : (
        <p className="text-sm text-ink-muted">
          The authors, series and genres you love. You can also answer a few questions, feature a review or a shelf, and put it all in your own order.
        </p>
      )}
    </section>
  );
}

/** The owner's answers to the questions they picked. */
export function PromptsPanel({ prompts, filterProfanity }: { prompts: PromptAnswer[]; filterProfanity: boolean }) {
  if (prompts.length === 0) return null;
  return (
    <section aria-labelledby="questions-title">
      <h2 id="questions-title" className="sr-only">
        Questions
      </h2>
      <ul className="grid grid-cols-1 gap-3 sm:grid-cols-3">
        {prompts.map((p) => (
          <li key={p.key} className="glass flex flex-col gap-2 rounded-2xl p-card">
            <p className={eyebrow}>{promptLabel(p.key)}</p>
            <p className="font-page text-lg leading-snug text-ink">{displayText(p.answer, filterProfanity)}</p>
          </li>
        ))}
      </ul>
    </section>
  );
}

/** One review the owner chose to show, with the rest on the book's page when it's long. */
export function FeaturedReviewPanel({
  review,
  ownerId,
  isMe,
  filterProfanity,
}: {
  review: FeaturedReview;
  ownerId: string;
  isMe: boolean;
  filterProfanity: boolean;
}) {
  const excerpt = reviewExcerpt(review.review);
  const words = <p className="whitespace-pre-line text-ink">{displayText(excerpt.text, filterProfanity)}</p>;
  return (
    <section aria-labelledby="featured-review-title" className="glass grid grid-cols-[auto_1fr] gap-x-5 gap-y-3 rounded-[28px] p-card">
      {/* On a phone the cover and title lead and the words run the card's full width; wider, the words sit beside the cover. */}
      <BookMenu bookId={review.id} title={review.title} compact className="shrink-0 self-start sm:row-span-2">
        <Link href={`/books/${review.id}`} className="block rounded-[6px]">
          <LitBook>
            <MorphCover bookId={review.id} title={review.title} authors={review.authors} src={review.cover_url} className="w-16 sm:w-24" />
          </LitBook>
        </Link>
      </BookMenu>
      <div className="flex min-w-0 flex-col gap-1.5 self-center sm:self-start">
        <p id="featured-review-title" className={eyebrow}>
          Featured review
        </p>
        <Link href={`/books/${review.id}`} className="font-page text-2xl font-semibold leading-tight text-ink hover:underline">
          {review.title}
        </Link>
        {review.authors.length > 0 && <p className="text-sm text-ink-muted">{review.authors.join(", ")}</p>}
        {review.rating != null && <Stars rating={review.rating} />}
      </div>
      <div className="col-span-2 flex min-w-0 flex-col gap-1.5 sm:col-span-1 sm:col-start-2">
        {review.has_spoilers ? (
          <details>
            <summary className="cursor-pointer text-sm text-ink-muted hover:text-ink">Contains spoilers. Show review</summary>
            <div className="mt-2">{words}</div>
          </details>
        ) : (
          words
        )}
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1 pt-1">
          {excerpt.cut && (
            <Link href={`/books/${review.id}`} className={change}>
              Read the full review
            </Link>
          )}
          {isMe ? (
            <Link href="/profile/customize#featured-review" className={change}>
              Change
            </Link>
          ) : (
            <div className="-ml-3.5">
              <ReportButton subjectType="user" subjectId={ownerId} label="Report review" />
            </div>
          )}
        </div>
      </div>
    </section>
  );
}

/** One of the owner's shelves, covers out. */
export function FeaturedShelfPanel({
  shelf,
  isMe,
  seeAllHref,
  filterProfanity,
}: {
  shelf: FeaturedShelf;
  isMe: boolean;
  /** The whole shelf in the bookcase below; left out when the bookcase is hidden. */
  seeAllHref: string | null;
  filterProfanity: boolean;
}) {
  return (
    <section aria-labelledby="featured-shelf-title" className="flex flex-col gap-4">
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
        <PageHeading id="featured-shelf-title">{displayText(shelf.name, filterProfanity)}</PageHeading>
        <div className="flex items-baseline gap-4">
          {seeAllHref && shelf.count > 0 && (
            <Link href={seeAllHref} className={change}>
              See all {shelf.count}
            </Link>
          )}
          {isMe && (
            <Link href="/profile/customize#featured-shelf" className={change}>
              Change
            </Link>
          )}
        </div>
      </div>
      {shelf.description && <p className="text-ink-muted">{displayText(shelf.description, filterProfanity)}</p>}
      {shelf.books.length === 0 ? (
        <p className="glass rounded-2xl p-card text-sm text-ink-muted">{isMe ? "This shelf is empty. Add books to it in your Library." : "Nothing on this shelf yet."}</p>
      ) : (
        <ul className="grid grid-cols-4 gap-3 sm:grid-cols-6">
          {shelf.books.map((b) => (
            <li key={b.id}>
              <BookMenu bookId={b.id} title={b.title} compact>
                <Link href={`/books/${b.id}`} className="block rounded-[6px]" title={b.title}>
                  <LitBook>
                    <MorphCover bookId={b.id} title={b.title} authors={b.authors} src={b.cover_url} className="w-full" />
                  </LitBook>
                </Link>
              </BookMenu>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
