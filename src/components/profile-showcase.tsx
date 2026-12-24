import Link from "next/link";
import { PageHeading } from "@/components/profile-space";
import { ReportButton } from "@/components/report-button";
import { Stars } from "@/components/star-rating";
import { MorphCover } from "@/components/cover-morph";
import { authorHref } from "@/domain/author-search";
import { displayText } from "@/domain/moderation";
import { promptLabel, reviewExcerpt, type Favorites, type FeaturedReview, type FeaturedShelf, type PromptAnswer } from "@/domain/profile-showcase";
import { BookMenu } from "@/components/book-menu";

const eyebrow = "text-page-accent text-xs font-semibold uppercase tracking-wider";
const chip = "inline-flex rounded-full border border-line px-3 py-1 text-sm text-ink";
const change = "tap-target text-sm font-medium text-ink underline-offset-2 hover:underline";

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

/** Favorite authors, series and genres, as rows of chips. */
export function FavoritesPanel({
  favorites,
  genres,
  isMe,
  filterProfanity,
}: {
  favorites: Favorites;
  genres: string[];
  isMe: boolean;
  filterProfanity: boolean;
}) {
  const any = favorites.authors.length + favorites.series.length + genres.length > 0;
  if (!any && !isMe) return null;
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
        <dl className="flex flex-col gap-3">
          <Chips label="Authors" names={favorites.authors} filterProfanity={filterProfanity} href={authorHref} />
          <Chips label="Series" names={favorites.series} filterProfanity={filterProfanity} />
          <Chips label="Genres" names={genres} filterProfanity={filterProfanity} />
        </dl>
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
          <MorphCover bookId={review.id} title={review.title} authors={review.authors} src={review.cover_url} className="w-16 sm:w-24" />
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
                  <MorphCover bookId={b.id} title={b.title} authors={b.authors} src={b.cover_url} className="w-full" />
                </Link>
              </BookMenu>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
