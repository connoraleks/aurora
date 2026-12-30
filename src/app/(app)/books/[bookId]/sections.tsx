import Link from "next/link";
import { RaceLine, type RacePerson } from "@/components/race-line";
import { FinishTimes } from "@/components/finish-times";
import { ReportButton } from "@/components/report-button";
import { ReviewBody } from "@/components/review-card";
import { ShareLinkButton } from "@/components/share-link-button";
import { Stars } from "@/components/star-rating";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { SectionCard } from "@/components/ui/section-card";
import {
  DESCRIPTION_SOURCE_LABEL,
  compactCount,
  headlineRating,
  peopleFoldLine,
  peopleSummary,
  personLine,
  personNote,
  type BookPerson,
  type PersonStatus,
} from "@/domain/book-page";
import { awardHref, decadeOf } from "@/domain/awards";
import type { FinishTime } from "@/domain/finish-times";
import { displayText } from "@/domain/moderation";
import { reviewPart, type ReviewCard } from "@/domain/reviews";
import type { RaceRow } from "@/domain/race";
import { cn } from "@/lib/cn";
import type { BookAward } from "@/lib/award-lists";
import { getBookDetails, getBookPeople, getBookRatings } from "@/lib/book-details";
import type { BookReview, ProgressEventRow } from "@/lib/data";
import { AddQuote, QuoteItem, type QuoteBook } from "@/components/quotes";
import { COVERED_ON_BOOK, lockedQuotesMessage, splitQuotes } from "@/domain/quotes";
import { getBookQuotes } from "@/lib/quotes";
import { MarkItem } from "@/components/marks";
import { marksSummary } from "@/domain/marks";
import { getBookMarks } from "@/lib/marks";
import { preload } from "@/lib/preload";
import { ReadingLogEntry, ReadingLogList, describeEvent } from "@/components/reading-log-row";
import { ReadersFold } from "@/components/what-readers-say";
import { formatCount } from "@/domain/words";
import { Suspense } from "react";
import { Description } from "./description";
import { FoldArrow, MORE_ICON, MoreRow } from "./more-list";

/** One of the page's cards: a heading, an optional note beside it, and its content (shared with Social). */
export const Section = SectionCard;

const Rule = () => <div className="h-px bg-line" />;

function Icon({ d, className }: { d: string; className?: string }) {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className={cn("size-4 shrink-0", className)} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d={d} />
    </svg>
  );
}

const ICON = {
  chat: "M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-7l-4 3.5V17H6a2 2 0 0 1-2-2z",
  calendar: "M6 5h12a2 2 0 0 1 2 2v11a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2zM4 10h16M9 3v4M15 3v4",
  people: "M9 12a3 3 0 1 0 0-6 3 3 0 0 0 0 6zM3 19c0-3 2.7-5 6-5s6 2 6 5M17 10.3a2.3 2.3 0 1 0 0-4.6M16 14c3 0 5 1.6 5 4.5",
};

// ---------------------------------------------------------------------------
// Header extras: genres and the headline rating load after the page (outside catalogs).
// ---------------------------------------------------------------------------

/**
 * Starts the reads the sections in this file wait on, so they go to the database beside the
 * page's own reads instead of a round later. Each loader is remembered for the request, so
 * the section that asks again gets the same answer. Call it before the page's first await.
 */
export function preloadBookSections(bookId: string): void {
  preload(getBookDetails(bookId), getBookRatings(bookId), getBookPeople(bookId), getBookQuotes(bookId), getBookMarks(bookId));
}

/** Up to three genre chips over the title; each opens Discover for that genre. */
export async function HeroGenres({ bookId }: { bookId: string }) {
  const details = await getBookDetails(bookId);
  if (!details || details.genres.length === 0) return null;
  return (
    <ul className="flex flex-wrap gap-1.5">
      {details.genres.map((g) => (
        <li key={g.slug}>
          <Link
            href={`/shelf/discover?genre=${g.slug}`}
            className="inline-flex h-7 items-center rounded-full border border-line bg-surface px-2.5 text-xs font-medium text-ink hover:border-line-strong"
          >
            {g.label}
          </Link>
        </li>
      ))}
    </ul>
  );
}

/** "★ 3.9 (12.4k)" beside the title: the rating with the most votes behind it. */
export async function HeroRating({ bookId }: { bookId: string }) {
  const ratings = await getBookRatings(bookId);
  const top = ratings ? headlineRating(ratings) : null;
  if (!top) return null;
  return (
    <a
      href="#readers"
      title={`${top.average.toFixed(1)} from ${formatCount(top.count)} ratings on ${top.source}`}
      className="inline-flex items-center gap-1 text-sm whitespace-nowrap"
    >
      <span className="font-semibold text-accent">
        <span aria-hidden>★ </span>
        {top.average.toFixed(1)}
      </span>
      <span className="text-xs text-ink-faint">({compactCount(top.count)})</span>
      <span className="sr-only">
        stars from {formatCount(top.count)} ratings on {top.source}
      </span>
    </a>
  );
}

/** Friends' and clubmates' photos in the header, with how many have the book. */
export async function HeroPeople({ bookId }: { bookId: string }) {
  const people = await getBookPeople(bookId);
  const summary = peopleSummary(people);
  if (!summary) return null;
  return (
    <a href="#people" className="inline-flex items-center gap-1.5 whitespace-nowrap">
      <span className="flex -space-x-1.5">
        {people.slice(0, 3).map((p) => (
          <Avatar key={p.user_id} name={p.display_name} src={p.avatar_url} size="sm" className="size-6 text-[10px] ring-2 ring-bg" />
        ))}
      </span>
      <span className="text-xs text-ink-faint">{summary}</span>
    </a>
  );
}

// ---------------------------------------------------------------------------
// With your people
// ---------------------------------------------------------------------------

export interface ClubContext {
  clubBookId: string;
  clubId: string;
  clubName: string;
  /** "current", "finished", "upcoming"… (club_books.status). */
  status: string;
  /** Unread discussion comments, for the club's current read. */
  newComments: number;
  meeting: { id: string; label: string; note: string | null } | null;
  race: RaceRow[];
}

function clubLine(status: string) {
  if (status === "current") return "is reading this";
  if (status === "finished") return "read this";
  return "has this lined up";
}

/**
 * Your clubs reading this book (meeting, where everyone is, the discussion) and the friends
 * and clubmates who have it, with what they thought. Reviews from readers with public
 * shelves follow, as before.
 */
export function PeopleCard({
  bookId,
  title,
  clubs,
  people,
  times,
  finished,
  reviews,
  cards = [],
  viewer,
  filterProfanity,
}: {
  bookId: string;
  title: string;
  clubs: ClubContext[];
  people: BookPerson[];
  /** Who finished it in how many days, and who is reading it now. */
  times: FinishTime[];
  /** Whether you have finished it: the finish times are open then. */
  finished: boolean;
  reviews: BookReview[];
  /** The same readers' copies as cards: the cheers and replies on what they made of it. */
  cards?: ReviewCard[];
  viewer: RacePerson | null;
  filterProfanity: boolean;
}) {
  const reviewBy = new Map(reviews.map((r) => [r.user_id, r]));
  const cardBy = new Map(cards.map((c) => [c.user.id, c]));
  // Your own, once friends have cheered or answered it. Its words are in "Your review" above.
  const own = viewer ? cardBy.get(viewer.id) : undefined;
  const mine = own && (own.cheers.length > 0 || own.reply_count > 0) ? own : null;
  const known = new Set(people.map((p) => p.user_id));
  const others = reviews.filter((r) => !known.has(r.user_id));
  const racePeople = new Map<string, RacePerson>(people.map((p) => [p.user_id, { id: p.user_id, username: p.username, display_name: p.display_name, avatar_url: p.avatar_url }]));
  if (viewer) racePeople.set(viewer.id, viewer);
  const empty = clubs.length === 0 && people.length === 0 && others.length === 0 && !mine;

  // Everyone with the book, friends and clubmates first, then other readers who reviewed it.
  const rows: PersonRowProps[] = [
    ...people.map((p) => ({
      userId: p.user_id,
      name: p.display_name,
      username: p.username,
      avatar: p.avatar_url,
      status: p.status,
      line: personLine(p),
      note: personNote(p),
      rating: p.rating ?? cardBy.get(p.user_id)?.rating ?? null,
      review: reviewBy.get(p.user_id) ?? null,
      card: cardBy.get(p.user_id) ?? null,
    })),
    ...others.map((r) => ({
      userId: r.user_id,
      name: r.profile?.display_name ?? "A reader",
      username: r.profile?.username ?? null,
      avatar: r.profile?.avatar_url ?? null,
      status: (r.status === "did_not_finish" ? "did_not_finish" : "finished") as PersonStatus,
      line: r.status === "did_not_finish" ? "didn't finish it" : "reviewed it",
      note: null,
      rating: r.rating,
      review: r,
      card: cardBy.get(r.user_id) ?? null,
    })),
  ];
  // One written review stays in view; everyone else folds into a single line, so the card
  // is short however many friends have the book. A lone person needs no fold.
  const featured = rows.find((r) => r.review?.review || r.card?.review);
  const rest = rows.filter((r) => r !== featured);
  const shown = featured ? [featured] : rest.length === 1 ? rest : [];
  const folded = rest.length === 1 && !featured ? [] : rest;
  const personRow = (r: PersonRowProps) => <PersonRow key={r.userId} {...r} viewerId={viewer?.id ?? null} filterProfanity={filterProfanity} />;

  return (
    <Section id="people" title="With your people">
      {empty && (
        <div className="flex flex-wrap items-center justify-between gap-3">
          <p className="text-sm text-ink-muted">None of your friends or clubs have this one yet.</p>
          <ShareLinkButton path={`/books/${bookId}`} title={title} label="Share it" />
        </div>
      )}
      {clubs.map((club, i) => (
        <div key={club.clubBookId} className="flex flex-col gap-3">
          {i > 0 && <Rule />}
          <div className="flex items-start gap-3">
            <span className="grid size-9 shrink-0 place-items-center rounded-xl bg-accent-soft text-accent">
              <Icon d={ICON.people} className="size-5" />
            </span>
            <div className="min-w-0 flex-1">
              <p className="text-sm font-semibold text-ink">
                <Link href={`/clubs/${club.clubId}`} className="hover:text-accent">
                  {club.clubName}
                </Link>{" "}
                {clubLine(club.status)}
              </p>
              {club.meeting && (
                <p className="text-xs text-ink-faint">
                  Meets {club.meeting.label}
                  {club.meeting.note ? ` · ${club.meeting.note}` : ""}
                </p>
              )}
            </div>
          </div>
          {club.race.length > 1 && <RaceLine rows={club.race} people={racePeople} viewerId={viewer?.id ?? null} readingIds={new Set()} />}
          <div className="flex flex-wrap gap-2">
            <Link
              href={`/clubs/${club.clubId}/books/${club.clubBookId}`}
              className={cn(
                "inline-flex h-10 flex-1 items-center justify-center gap-2 rounded-full border px-4 text-sm font-medium whitespace-nowrap",
                club.newComments > 0 ? "border-accent/50 bg-accent-soft text-accent" : "border-line bg-surface text-ink hover:border-line-strong",
              )}
            >
              <Icon d={ICON.chat} />
              Discussion{club.newComments > 0 ? ` · ${club.newComments} new` : ""}
            </Link>
            {club.meeting && (
              <Link
                href={`/clubs/${club.clubId}/meetings/${club.meeting.id}`}
                className="inline-flex h-10 flex-1 items-center justify-center gap-2 rounded-full border border-line bg-surface px-4 text-sm font-medium whitespace-nowrap text-ink hover:border-line-strong"
              >
                <Icon d={ICON.calendar} />
                Meeting
              </Link>
            )}
          </div>
        </div>
      ))}
      {clubs.length > 0 && (rows.length > 0 || mine) && <Rule />}
      {mine && viewer && (
        <div className="flex gap-3">
          <Avatar name={viewer.display_name} src={viewer.avatar_url} size="sm" className="mt-0.5" />
          <div className="flex min-w-0 flex-1 flex-col gap-1.5">
            <p className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-sm text-ink">
              <span className="font-semibold">Your {reviewPart(mine)}</span>
              {mine.rating != null && <Stars rating={mine.rating} starClassName="size-3.5" />}
            </p>
            <ReviewBody card={mine} viewerId={viewer.id} filterProfanity={filterProfanity} words={false} />
          </div>
        </div>
      )}
      {mine && rows.length > 0 && <Rule />}
      {shown.length > 0 && <ul className="flex flex-col divide-y divide-line">{shown.map(personRow)}</ul>}
      {folded.length > 0 && (
        <details className={cn("group/people", shown.length > 0 && "border-t border-line pt-1")}>
          <summary className="flex min-h-11 cursor-pointer list-none items-center gap-2.5 text-sm [&::-webkit-details-marker]:hidden">
            <span className="flex shrink-0 -space-x-1.5">
              {folded.slice(0, 3).map((r) => (
                <Avatar key={r.userId} name={r.name} src={r.avatar} size="sm" className="size-7 text-[10px] ring-2 ring-bg" />
              ))}
            </span>
            <span className="min-w-0 flex-1 text-ink-muted">{peopleFoldLine(folded.map((r) => ({ display_name: r.name, status: r.status })))}</span>
            <FoldArrow className="group-open/people:rotate-90" />
          </summary>
          <ul className="flex flex-col divide-y divide-line pt-2">{folded.map(personRow)}</ul>
        </details>
      )}
      <FinishTimes times={times} viewerId={viewer?.id ?? null} open={finished} />
    </Section>
  );
}

interface PersonRowProps {
  userId: string;
  name: string;
  username: string | null;
  avatar: string | null;
  status: PersonStatus;
  line: string;
  note: string | null;
  rating: number | null;
  review: BookReview | null;
  /** Their finished, rated or reviewed copy: brings the cheers and the replies. */
  card: ReviewCard | null;
}

function PersonRow({
  userId,
  name,
  username,
  avatar,
  line,
  note,
  rating,
  review,
  card,
  viewerId,
  filterProfanity,
}: PersonRowProps & { viewerId: string | null; filterProfanity: boolean }) {
  // With a card, ReviewBody shows the moods and the words itself (covered while you're partway through).
  const tags = review && !card ? [...review.moods, review.pace && `${review.pace} pace`].filter(Boolean) : [];
  return (
    <li className="flex gap-3 py-3 first:pt-0 last:pb-0">
      <Avatar name={name} src={avatar} size="sm" className="mt-0.5" />
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <p className="flex flex-wrap items-center gap-x-2 gap-y-0.5 text-sm text-ink">
          <span>
            {username ? (
              <Link href={`/people/${username}`} className="font-semibold hover:text-accent">
                {name}
              </Link>
            ) : (
              <span className="font-semibold">{name}</span>
            )}{" "}
            {line}
          </span>
          {rating != null && <Stars rating={rating} starClassName="size-3.5" />}
          {review?.status === "did_not_finish" && line !== "didn't finish it" && <Badge>Didn&apos;t finish</Badge>}
        </p>
        {note && <p className="text-xs text-ink-faint">{note}</p>}
        {tags.length > 0 && <p className="text-xs text-ink-faint first-letter:uppercase">{tags.join(" · ")}</p>}
        {card && <ReviewBody card={card} viewerId={viewerId} filterProfanity={filterProfanity} />}
        {!card &&
          review?.review &&
          (review.review_has_spoilers ? (
            <details className="text-sm text-ink-muted">
              <summary className="cursor-pointer text-ink-faint hover:text-ink">Contains spoilers. Show review</summary>
              <p className="mt-2 whitespace-pre-line">{displayText(review.review, filterProfanity)}</p>
            </details>
          ) : (
            <p className="text-sm whitespace-pre-line text-ink-muted">{displayText(review.review, filterProfanity)}</p>
          ))}
        {(review?.review || card?.review) && (
          <div className="-ml-3.5">
            <ReportButton subjectType="user" subjectId={userId} label="Report review" />
          </div>
        )}
      </div>
    </li>
  );
}

// ---------------------------------------------------------------------------
// About this book
// ---------------------------------------------------------------------------

/**
 * What the book is about, then what readers make of it. Pages, year and audiobook length
 * live in the header, so they aren't repeated here.
 */
export async function AboutCard({ bookId, series }: { bookId: string; series?: React.ReactNode }) {
  const details = await getBookDetails(bookId);
  if (!details) return null;
  const credit =
    details.description && details.descriptionSource ? (
      <span className="text-xs text-ink-faint">
        From{" "}
        {details.descriptionUrl ? (
          <a href={details.descriptionUrl} target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink-muted">
            {DESCRIPTION_SOURCE_LABEL[details.descriptionSource]}
          </a>
        ) : (
          DESCRIPTION_SOURCE_LABEL[details.descriptionSource]
        )}
      </span>
    ) : null;
  return (
    <Section id="about" title="About this book">
      {details.description ? (
        <Description text={details.description} credit={credit} />
      ) : (
        <p className="text-sm text-ink-muted">No description for this one yet.</p>
      )}
      {series}
      {details.awards.length > 0 && <AwardLines awards={details.awards} />}
      <Suspense fallback={null}>
        <ReadersFold bookId={bookId} id="readers" />
      </Suspense>
    </Section>
  );
}

/** What the book won and was up for, each leading to that year's list. */
function AwardLines({ awards }: { awards: BookAward[] }) {
  return (
    <ul className="flex flex-col text-sm">
      {awards.map((a) => (
        <li key={a.text}>
          <Link
            href={awardHref(a.award, { category: a.category, decade: decadeOf(a.year) })}
            className="flex min-h-11 items-center gap-2 text-ink-muted hover:text-ink sm:min-h-8"
          >
            <span aria-hidden className={a.won ? "text-accent" : "text-ink-faint"}>
              {a.won ? "★" : "☆"}
            </span>
            <span className="underline-offset-2 hover:underline">{a.text}</span>
          </Link>
        </li>
      ))}
    </ul>
  );
}

// ---------------------------------------------------------------------------
// Reading log
// ---------------------------------------------------------------------------

/**
 * Your log entries, newest first, behind one row that says where you last were. Each is dated
 * by the reader's own day (`timeZone`), the day the reading history files it under.
 */
export function ReadingLogRow({ events, bookId, summary, timeZone }: { events: ProgressEventRow[]; bookId: string; summary: string | null; timeZone: string }) {
  const dateFmt = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", timeZone });
  const latest = events[0];
  return (
    <MoreRow
      id="history"
      icon={MORE_ICON.log}
      label="Reading log"
      value={latest ? `${describeEvent(latest)} on ${dateFmt.format(new Date(latest.created_at))}` : "Nothing yet"}
    >
      {summary && <p className="text-xs text-ink-faint">{summary}</p>}
      {events.length === 0 ? (
        <p className="text-sm text-ink-muted">Your log entries will show up here.</p>
      ) : (
        <ReadingLogList
          rows={events.map((e, i) => (
            <ReadingLogEntry key={e.id} event={e} previousPage={events[i + 1]?.page ?? null} bookId={bookId} when={dateFmt.format(new Date(e.created_at))} />
          ))}
        />
      )}
    </MoreRow>
  );
}

// ---------------------------------------------------------------------------
// Quotes
// ---------------------------------------------------------------------------

/**
 * Quotes from this book, behind one row: yours (with "Add a quote" for any copy, paper
 * included), then the ones friends and clubmates saved. Quotes further on than you've read
 * are only counted; the database never sends them.
 */
export async function QuotesRow({ book, filterProfanity }: { book: QuoteBook; filterProfanity: boolean }) {
  const data = await getBookQuotes(book.id);
  const { mine, others } = splitQuotes(data.quotes);
  const locked = lockedQuotesMessage(data.lockedCount, data.nextLockedPercent);
  const source = { title: book.title, authors: book.authors, coverUrl: book.coverUrl };
  const value = mine.length > 0 ? `${mine.length} saved` : others.length > 0 ? `${others.length} from friends` : "Save a line you love";
  return (
    <MoreRow id="quotes" icon={MORE_ICON.quotes} label="Quotes" value={value}>
      {mine.length === 0 && (
        <p className="text-sm text-ink-muted">Keep the lines you love, from any copy. Type or paste one here, or select text in the iPhone reader.</p>
      )}
      {mine.length > 0 && (
        <ul className="flex flex-col gap-5">
          {mine.map((q) => (
            <QuoteItem key={q.id} quote={q} source={source} coveredText="" filterProfanity={filterProfanity} book={book} />
          ))}
        </ul>
      )}
      <AddQuote book={book} />
      {(others.length > 0 || locked) && (
        <>
          <Rule />
          <h3 className="text-xs font-medium tracking-wide text-ink-faint uppercase">From your friends and clubs</h3>
          {others.length > 0 && (
            <ul className="flex flex-col gap-5">
              {others.map((q) => (
                <QuoteItem
                  key={q.id}
                  quote={q}
                  byline={{ name: q.display_name, href: `/people/${q.username}`, avatar: { name: q.display_name, src: q.avatar_url } }}
                  source={source}
                  coveredText={COVERED_ON_BOOK}
                  filterProfanity={filterProfanity}
                />
              ))}
            </ul>
          )}
          {locked && <p className="text-sm text-ink-muted">{locked}</p>}
        </>
      )}
    </MoreRow>
  );
}

// ---------------------------------------------------------------------------
// Your highlights
// ---------------------------------------------------------------------------

/**
 * Your highlights from the iPhone reader, behind one row, in book order with their notes.
 * Only you see them. The row is left out until you have one, so a book you read on paper
 * doesn't carry an empty row. Same as BookHighlightsRow in the iPhone app.
 */
export async function HighlightsRow({ book }: { book: { id: string; title: string; authors: string[] } }) {
  const marks = await getBookMarks(book.id);
  if (marks.length === 0) return null;
  return (
    <MoreRow id="highlights" icon={MORE_ICON.highlights} label="Your highlights" value={marksSummary(marks)}>
      <p className="text-sm text-ink-muted">From the iPhone reader. Only you see these.</p>
      <ul className="flex flex-col gap-5">
        {marks.map((mark) => (
          <MarkItem key={mark.id} mark={mark} book={book} />
        ))}
      </ul>
    </MoreRow>
  );
}
