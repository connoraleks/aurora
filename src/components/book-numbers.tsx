import Link from "next/link";
import type { ReactNode } from "react";
import { AuthorLinks } from "@/components/author-links";
import { FirstRows, RankedCard } from "@/components/book-numbers-lists";
import { BookMenu } from "@/components/book-menu";
import { Star, Stars } from "@/components/star-rating";
import { StatTile } from "@/components/stats";
import { BookCover } from "@/components/ui/book-cover";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { menuItem } from "@/components/ui/menu";
import { Check, PickOne } from "@/components/ui/menu-icons";
import { PickMenu } from "@/components/ui/pick-menu";
import { Popover } from "@/components/ui/popover";
import { ProgressBar } from "@/components/ui/progress";
import { authorHref } from "@/domain/author-search";
import {
  BOOK_ORDERS,
  formatsLine,
  groupBooks,
  scopeLabel,
  scopeParam,
  type BookNumbers,
  type BookOrder,
  type NumbersBook,
  type NumbersChart,
  type NumbersFact,
  type NumbersGroup,
  type NumbersScope,
  type NumbersTeaser,
} from "@/domain/book-numbers";
import { shortDay } from "@/domain/days";
import { formatHours } from "@/domain/stats";
import { counted, formatCount, possessive } from "@/domain/words";
import { cn } from "@/lib/cn";

/** Whose numbers these are: yours, or somebody's whose library you can see (by first name). */
export type Whose = { mine: true } | { mine: false; name: string };

/** The page's name: "Your books in numbers", "Priya's books in numbers". */
export const numbersTitle = (whose: Whose): string =>
  `${whose.mine ? "Your" : possessive(whose.name)} books in numbers`;

/** The list of books behind one number. */
export const behindHref = (base: string, scope: NumbersScope, chart: NumbersChart, key = ""): string =>
  `${base}/books?scope=${scopeParam(scope)}&in=${chart}${key ? `&is=${encodeURIComponent(key)}` : ""}`;

const scopeHref = (base: string, scope: NumbersScope) => `${base}?scope=${scopeParam(scope)}`;

/** "★ 4.1": an average, small, beside a count. */
function Average({ stars, className }: { stars: number | null; className?: string }) {
  if (stars == null) return null;
  return (
    <span className={cn("inline-flex items-center gap-1 text-ink-muted tabular-nums", className)}>
      <Star fill={1} className="size-3.5" />
      <span aria-hidden>{stars.toFixed(1)}</span>
      <span className="sr-only">{`average ${stars.toFixed(1)} stars`}</span>
    </span>
  );
}

/**
 * This year, all time, or an earlier year. The first two are a switch; the years before sit
 * in a menu, so ten years of reading don't make ten buttons.
 */
function ScopeSwitch({ base, numbers }: { base: string; numbers: BookNumbers }) {
  const { scope, years } = numbers;
  // The switch's year is the one being shown when it is the latest, else the latest.
  const latest = years[0];
  const earlier = years.slice(1);
  const onEarlier = scope.kind === "year" && scope.year !== latest;
  const segment = (on: boolean) =>
    cn(
      "flex min-h-11 flex-1 items-center justify-center gap-1.5 rounded-full px-4 text-sm font-medium whitespace-nowrap transition-colors sm:min-h-9",
      on ? "bg-primary text-primary-ink" : "text-ink-muted hover:text-ink",
    );
  return (
    <nav aria-label="Which books" className="glass flex w-full max-w-md rounded-2xl p-1">
      <Link
        href={scopeHref(base, { kind: "year", year: latest })}
        aria-current={scope.kind === "year" && !onEarlier ? "page" : undefined}
        className={segment(scope.kind === "year" && !onEarlier)}
      >
        {latest}
      </Link>
      <Link
        href={scopeHref(base, { kind: "all" })}
        aria-current={scope.kind === "all" ? "page" : undefined}
        className={segment(scope.kind === "all")}
      >
        All time
      </Link>
      {earlier.length > 0 && (
        <div className="flex-1">
          <Popover
            key={scopeParam(scope)}
            menu
            floating
            ariaLabel={onEarlier ? `${scopeLabel(scope)}. Choose another year` : "Earlier years"}
            panelClassName="max-h-[60dvh] w-40 overflow-y-auto"
            buttonClassName={cn(segment(onEarlier), "w-full")}
            label={
              <>
                <span>{onEarlier ? scopeLabel(scope) : "Earlier years"}</span>
                <PickOne />
              </>
            }
          >
            {earlier.map((year) => {
              const on = scope.kind === "year" && scope.year === year;
              return (
                <Link
                  key={year}
                  role="menuitemradio"
                  aria-checked={on}
                  href={scopeHref(base, { kind: "year", year })}
                  className={menuItem}
                >
                  {year}
                  {on && <Check />}
                </Link>
              );
            })}
          </Popover>
        </div>
      )}
    </nav>
  );
}

/** A row of a card: what it is on the left, its answer on the right. */
function Fact({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="flex items-baseline justify-between gap-4 py-2.5 text-sm">
      <dt className="shrink-0 text-ink-muted">{label}</dt>
      <dd className="min-w-0 text-right font-semibold text-ink">{children}</dd>
    </div>
  );
}

/** A book named as an answer ("Frankenstein, 1818"), opening its page. */
function FactBook({ fact }: { fact: NumbersFact }) {
  return (
    <Link href={`/books/${fact.id}`} className="hover:underline">
      {fact.title}, {fact.detail}
    </Link>
  );
}

/**
 * Upright bars, one for each rating or decade, tallest for the most books. A bar with books
 * behind it opens them; `mark` is the one the card talks about.
 */
function Columns({
  groups,
  label,
  href,
  mark,
  axis,
}: {
  groups: NumbersGroup[];
  label: string;
  href: (g: NumbersGroup) => string;
  mark?: string;
  axis: (g: NumbersGroup, i: number) => string;
}) {
  return (
    <ul
      aria-label={label}
      className="grid h-36 items-end gap-1"
      style={{ gridTemplateColumns: `repeat(${groups.length}, minmax(0, 1fr))` }}
    >
      {groups.map((g, i) => {
        const words = `${g.label}: ${counted(g.books, "book")}`;
        const column = (
          <>
            <span className="flex w-full flex-1 flex-col items-center justify-end gap-1">
              {g.books > 0 && (
                <span aria-hidden className="text-[11px] text-ink-muted tabular-nums">
                  {g.books}
                </span>
              )}
              <span
                className={cn(
                  "w-full rounded-t-md rounded-b-[3px]",
                  g.books === 0 ? "bg-surface-sunken" : g.key === mark ? "bg-aurora" : "bg-accent/45",
                )}
                style={{ height: g.books > 0 ? `${Math.max(6, g.bar * 100)}%` : 3 }}
              />
            </span>
            <span aria-hidden className="h-4 text-[11px] whitespace-nowrap text-ink-faint">
              {axis(g, i)}
            </span>
            <span className="sr-only">{words}</span>
          </>
        );
        return (
          <li key={g.key} className="flex h-full min-w-0" title={words}>
            {g.books > 0 ? (
              <Link
                href={href(g)}
                className="flex h-full w-full flex-col items-center gap-1.5 rounded-lg transition-colors hover:bg-surface-sunken/60"
              >
                {column}
              </Link>
            ) : (
              <span className="flex h-full w-full flex-col items-center gap-1.5">{column}</span>
            )}
          </li>
        );
      })}
    </ul>
  );
}

/** A row with a bar under it: a genre, a length. Opens its books. */
function BarRow({ group, href, detail }: { group: NumbersGroup; href: string; detail?: ReactNode }) {
  const row = (
    <>
      <span className="flex items-baseline justify-between gap-3">
        <span className="min-w-0 truncate font-semibold text-ink group-hover:underline">{group.label}</span>
        <span className="flex shrink-0 items-center gap-2.5 text-sm text-ink-muted tabular-nums">
          {counted(group.books, "book")}
          {detail}
        </span>
      </span>
      <ProgressBar value={group.bar * 100} label={`${group.label}: ${counted(group.books, "book")}`} />
    </>
  );
  return (
    <li>
      {group.books > 0 ? (
        <Link href={href} className="group flex flex-col gap-2 py-3">
          {row}
        </Link>
      ) : (
        <span className="flex flex-col gap-2 py-3">{row}</span>
      )}
    </li>
  );
}

/** An author's row: their name and count, and the covers of what was read. */
function AuthorRow({
  group,
  href,
  library,
}: {
  group: NumbersGroup;
  href: string;
  library: Record<string, NumbersBook>;
}) {
  const covers = group.ids
    .map((id) => library[id])
    .filter((b): b is NumbersBook => !!b)
    .slice(0, 4);
  return (
    <li>
      <Link href={href} className="group flex items-center justify-between gap-3 py-3">
        <span className="flex min-w-0 flex-col gap-0.5">
          <span className="truncate font-semibold text-ink group-hover:underline">{group.label}</span>
          <span className="flex items-center gap-2.5 text-sm text-ink-muted tabular-nums">
            {counted(group.books, "book")}
            <Average stars={group.average} />
          </span>
        </span>
        <span aria-hidden className="flex shrink-0 gap-1">
          {covers.map((b) => (
            <BookCover key={b.id} title={b.title} src={b.coverUrl} className="w-6" />
          ))}
        </span>
      </Link>
    </li>
  );
}

/**
 * Your books in numbers: one reader's finished books by rating, genre, author, decade and
 * length. `base` is where the page lives (/stats/numbers, or /people/<name>/numbers).
 */
export function BookNumbersView({
  numbers,
  base,
  whose,
  datesShown,
}: {
  numbers: BookNumbers;
  base: string;
  whose: Whose;
  datesShown: boolean;
}) {
  const { scope, ratings, genres, authors, decades, length, library } = numbers;
  const behind = (chart: NumbersChart, key = "") => behindHref(base, scope, chart, key);
  const you = whose.mine;
  const genreRows = (list: NumbersGroup[]) =>
    list.map((g) => (
      <BarRow key={g.key} group={g} href={behind("genre", g.key)} detail={<Average stars={g.average} />} />
    ));
  const authorRows = (list: NumbersGroup[]) =>
    list.map((g) => <AuthorRow key={g.key} group={g} href={behind("author", g.key)} library={library} />);

  return (
    <div className="flex flex-col gap-6">
      {datesShown && numbers.years.length > 0 ? (
        <ScopeSwitch base={base} numbers={numbers} />
      ) : (
        !you && (
          <p className="text-sm text-ink-muted">All time. {whose.name} keeps when they read each book to themselves.</p>
        )
      )}

      <section aria-label="In short" className="grid grid-cols-2 gap-3 md:grid-cols-4">
        <Link href={behind("all")} className="rounded-2xl transition-opacity hover:opacity-90">
          <StatTile label="Books finished" value={formatCount(numbers.all.books)} className="h-full" />
        </Link>
        <StatTile
          label="Average rating"
          value={numbers.all.average != null ? numbers.all.average.toFixed(1) : "None"}
        />
        <StatTile label="Pages in those books" value={formatCount(numbers.pages)} />
        <StatTile label="Listened" value={formatHours(numbers.seconds)} />
      </section>

      {/* One column on a phone, in the order of the page; three side by side on a wide screen. */}
      <div className="flex flex-col gap-6 lg:grid lg:grid-cols-3 lg:items-start">
        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <Card className="order-1">
            <CardHeader>
              <CardTitle>Ratings</CardTitle>
              <span className="text-sm text-ink-muted">{formatCount(ratings.rated)} rated</span>
            </CardHeader>
            <CardBody className="flex flex-col gap-2">
              {ratings.rated > 0 ? (
                <Columns
                  groups={ratings.bars}
                  label="Books by rating, half a star to five stars"
                  href={(g) => behind("rating", g.key)}
                  mark={ratings.most?.key}
                  // Whole stars only under the bars: ten labels don't fit a phone.
                  axis={(_, i) => (i === 0 ? "½" : i % 2 === 1 ? String((i + 1) / 2) : "")}
                />
              ) : (
                <p className="text-sm text-ink-muted">
                  {you ? "Rate a book you finished and your ratings line up here." : "Nothing rated yet."}
                </p>
              )}
              <dl className="flex flex-col divide-y divide-line border-t border-line">
                {ratings.most && (
                  <Fact label={you ? "You give most often" : "Gives most often"}>
                    <Link href={behind("rating", ratings.most.key)} className="hover:underline">
                      {ratings.most.label}
                    </Link>
                  </Fact>
                )}
                {ratings.rated > 0 && (
                  <Fact label="Five stars">
                    {ratings.five.books > 0 ? (
                      <Link href={behind("rating", ratings.five.key)} className="hover:underline">
                        {counted(ratings.five.books, "book")}
                      </Link>
                    ) : (
                      "None yet"
                    )}
                  </Fact>
                )}
                {ratings.unrated.books > 0 && (
                  <Fact label="Not rated yet">
                    <Link href={behind("rating", ratings.unrated.key)} className="hover:underline">
                      {counted(ratings.unrated.books, "book")}
                      {you && (
                        <>
                          {" · "}
                          <span className="text-accent">Rate them</span>
                        </>
                      )}
                    </Link>
                  </Fact>
                )}
              </dl>
            </CardBody>
          </Card>

          <Card className="order-5">
            <CardHeader>
              <CardTitle>Length</CardTitle>
              {length.averagePages != null && (
                <span className="text-sm text-ink-muted">average {formatCount(length.averagePages)} pages</span>
              )}
            </CardHeader>
            <CardBody className="flex flex-col">
              <ul className="flex flex-col divide-y divide-line">
                {length.bars.map((g) => (
                  <BarRow key={g.key} group={g} href={behind("length", g.key)} />
                ))}
              </ul>
              <dl className="flex flex-col divide-y divide-line border-t border-line">
                {length.longest && (
                  <Fact label="Longest">
                    <FactBook fact={length.longest} />
                  </Fact>
                )}
                {length.formats.length > 0 && (
                  <Fact label={you ? "How you read them" : "How they were read"}>
                    <span aria-label={formatsLine(numbers)}>
                      {length.formats.map((f, i) => (
                        <span key={f.key}>
                          {i > 0 && " · "}
                          <Link href={behind("format", f.key)} className="whitespace-nowrap hover:underline">
                            {formatCount(f.books)} {f.label.toLowerCase()}
                          </Link>
                        </span>
                      ))}
                    </span>
                  </Fact>
                )}
              </dl>
            </CardBody>
          </Card>
        </div>

        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <div className="order-2">
            <RankedCard
              title="Genres"
              most={
                genres.most.length > 0 ? (
                  <FirstRows rows={genreRows(genres.most)} more={`Show all ${genres.most.length} genres`} />
                ) : (
                  <p className="text-sm text-ink-muted">No genres known yet.</p>
                )
              }
              best={
                genres.best.length > 0 ? (
                  <FirstRows rows={genreRows(genres.best)} more={`Show all ${genres.best.length} genres`} />
                ) : null
              }
              bestEmpty="A genre is ranked here once three of its books are rated."
              footer={
                genres.none && (
                  <p className="text-sm text-ink-muted">
                    {counted(genres.none.books, "book has", "books have")} no genre yet.{" "}
                    <Link href={behind("genre", genres.none.key)} className="font-semibold text-accent hover:underline">
                      {you ? "Sort them" : "See them"}
                    </Link>
                  </p>
                )
              }
            />
          </div>

          {decades.bars.length > 0 && (
            <Card className="order-4">
              <CardHeader>
                <CardTitle>Decades</CardTitle>
                <span className="text-sm text-ink-muted">when the books first came out</span>
              </CardHeader>
              <CardBody className="flex flex-col gap-2">
                <Columns
                  groups={decades.bars}
                  label="Books by the decade they first came out"
                  href={(g) => behind("decade", g.key)}
                  mark={decades.bars.reduce((top, g) => (g.books > top.books ? g : top)).key}
                  axis={(g) => g.label}
                />
                <dl className="flex flex-col divide-y divide-line border-t border-line">
                  {decades.best && (
                    <Fact label={you ? "You rated highest" : "Rated highest"}>
                      <Link
                        href={behind("decade", decades.best.key)}
                        className="inline-flex items-center gap-2 hover:underline"
                      >
                        {decades.best.label}
                        <Average stars={decades.best.average} className="font-normal" />
                      </Link>
                    </Fact>
                  )}
                  {decades.oldest && (
                    <Fact label="Oldest">
                      <FactBook fact={decades.oldest} />
                    </Fact>
                  )}
                  {decades.newest && decades.newest.id !== decades.oldest?.id && (
                    <Fact label="Newest">
                      <FactBook fact={decades.newest} />
                    </Fact>
                  )}
                </dl>
              </CardBody>
            </Card>
          )}
        </div>

        <div className="contents lg:flex lg:flex-col lg:gap-6">
          <div className="order-3">
            <RankedCard
              title="Authors"
              most={<FirstRows rows={authorRows(authors.most)} more="Show more authors" />}
              best={
                authors.best.length > 0 ? <FirstRows rows={authorRows(authors.best)} more="Show more authors" /> : null
              }
              bestEmpty="An author is ranked here once two of their books are rated."
              footer={
                <dl className="flex flex-col divide-y divide-line border-t border-line">
                  <Fact label={you ? "Authors you read" : "Authors read"}>{formatCount(authors.count)}</Fact>
                  {authors.fresh && authors.fresh.books > 0 && (
                    <Fact label={you ? "New to you this year" : "New this year"}>
                      <Link href={behind("author", authors.fresh.key)} className="hover:underline">
                        {formatCount(authors.fresh.books)}
                      </Link>
                    </Fact>
                  )}
                </dl>
              }
            />
          </div>
        </div>
      </div>
    </div>
  );
}

/**
 * The books behind one number, best rated first unless asked otherwise. `self` is this page's
 * own address without the order, for the order menu.
 */
export function NumbersBooksView({
  numbers,
  group,
  order,
  self,
  authorName,
}: {
  numbers: BookNumbers;
  group: NumbersGroup;
  order: BookOrder;
  self: string;
  authorName?: string | null;
}) {
  const books = groupBooks(numbers, group, order);
  return (
    <Card>
      <CardHeader className="flex-wrap items-center">
        <CardTitle>{counted(books.length, "book")}</CardTitle>
        <PickMenu
          what="Order"
          chosen={order}
          choices={BOOK_ORDERS.map((o) => ({ id: o.key, label: o.label, href: `${self}&order=${o.key}` }))}
        />
      </CardHeader>
      <CardBody className="flex flex-col gap-3">
        <ul className="flex flex-col divide-y divide-line">
          {books.map((book) => (
            <li key={book.id} className="py-3">
              <BookMenu bookId={book.id} title={book.title} compact>
                <div className="flex items-center gap-4">
                  <Link href={`/books/${book.id}`} tabIndex={-1} aria-hidden>
                    <BookCover title={book.title} src={book.coverUrl} className="w-12" />
                  </Link>
                  <div className="flex min-w-0 flex-col gap-1">
                    <Link
                      href={`/books/${book.id}`}
                      className="font-display text-lg leading-snug font-semibold text-ink hover:underline"
                    >
                      {book.title}
                    </Link>
                    {book.authors.length > 0 && (
                      <span className="text-sm text-ink-muted">
                        <AuthorLinks authors={book.authors} />
                      </span>
                    )}
                    <span className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-ink-muted">
                      {book.rating != null ? <Stars rating={book.rating} /> : <span>Not rated</span>}
                      {book.finishedOn && (
                        <span>
                          Finished {shortDay(book.finishedOn)}
                          {numbers.scope.kind === "all" ? `, ${book.finishedOn.slice(0, 4)}` : ""}
                        </span>
                      )}
                    </span>
                  </div>
                </div>
              </BookMenu>
            </li>
          ))}
        </ul>
        {authorName && (
          <Link
            href={authorHref(authorName)}
            className="tap-target self-start text-sm font-semibold text-accent hover:underline"
          >
            Everything by {authorName}
          </Link>
        )}
      </CardBody>
    </Card>
  );
}

/**
 * The few lines that lead to the page: on Your reading, and in the Reading panel of a
 * profile. Rows only, so each place gives them its own card.
 */
export function NumbersTeaserRows({ teaser, href, whose }: { teaser: NumbersTeaser; href: string; whose: Whose }) {
  const scoped = teaser.scope.kind === "year" ? ` in ${teaser.scope.year}` : "";
  return (
    <div className="flex flex-col">
      <dl className="flex flex-col divide-y divide-line">
        {teaser.genres.length > 0 && (
          <div className="flex flex-col gap-2 py-2.5 text-sm">
            <dt className="text-ink-muted">
              {whose.mine ? "You read" : "Reads"} most{scoped}
            </dt>
            <dd className="flex flex-wrap gap-1.5">
              {teaser.genres.map((g) => (
                <span
                  key={g.slug}
                  className="inline-flex items-center gap-1.5 rounded-full border border-line px-3 py-1 font-semibold text-ink"
                >
                  {g.label}
                  <span className="font-normal text-ink-muted tabular-nums">{g.books}</span>
                </span>
              ))}
            </dd>
          </div>
        )}
        {teaser.author && <Fact label="Most read author">{teaser.author.name}</Fact>}
        {teaser.average != null && (
          <Fact label="Average rating">
            <Average stars={teaser.average} className="font-semibold text-ink" />
          </Fact>
        )}
      </dl>
      <Link href={href} className="tap-target self-start pt-2 text-sm font-semibold text-accent hover:underline">
        {numbersTitle(whose)}
      </Link>
    </div>
  );
}
