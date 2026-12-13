import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { Suspense } from "react";
import { WhatReadersSay } from "@/components/what-readers-say";
import { Badge } from "@/components/ui/badge";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { Input } from "@/components/ui/field";
import { ProgressBar } from "@/components/ui/progress";
import { describeProgress, formatDuration } from "@/domain/progress";
import { dayKey, describeFinish, estimateFinish, projectedPercent } from "@/domain/stats";
import { ReportButton } from "@/components/report-button";
import { Stars } from "@/components/star-rating";
import { Avatar } from "@/components/ui/avatar";
import { displayText } from "@/domain/moderation";
import { shelveNotice } from "@/domain/shelve";
import { Alert } from "@/components/ui/alert";
import { averageStars, formatStars, topMoods } from "@/domain/reviews";
import { NewShelfForm } from "@/components/shelf-forms";
import { describeSeries, hardcoverSeriesUrl } from "@/domain/hardcover";
import { COMIC_KIND_LABEL, COMIC_KINDS, comicLabel } from "@/domain/comics";
import { getBookChapters, getBookPage, getMyCollections, getMyProfile, getMySettings, type BookComic, type BookReview, type BookRow, type BookSeries, type ProgressEventRow, type ShelfEntry, type ShelfStatus } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { seriesOf } from "@/domain/series-shelf";
import { deleteProgressEventAction, removeFromShelfAction, setComicKindAction, setSeriesAction, updateShelfAction } from "../actions";
import { CatchUpForm } from "./comic-panel";
import { toggleShelfBookAction } from "../../shelf/actions";
import { AddToLibrary } from "./add-to-library";
import { ChaptersPanel } from "./chapters-panel";
import { ProgressLogger } from "./progress-logger";
import { ReviewForm } from "./review-form";

export const metadata: Metadata = { title: "Book" };

const STATUS_LABEL: Record<ShelfStatus, string> = {
  want_to_read: "Want to read",
  reading: "Reading",
  finished: "Finished",
  did_not_finish: "Did not finish",
};

function describeEvent(e: ProgressEventRow) {
  if (e.page != null) return `Page ${e.page}`;
  if (e.position_seconds != null) return `${formatDuration(e.position_seconds)} in`;
  return `${Math.floor(e.percent)}%`;
}

const dateFmt = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", year: "numeric" });

/** Friends' and clubmates' ratings and reviews, with a summary line. */
function FriendsReviews({ reviews, filterProfanity }: { reviews: BookReview[]; filterProfanity: boolean }) {
  if (reviews.length === 0) return null;
  const avg = averageStars(reviews.map((r) => r.rating));
  const rated = reviews.filter((r) => r.rating != null).length;
  const moods = topMoods(reviews.map((r) => r.moods));
  return (
    <Card>
      <CardHeader>
        <CardTitle>What friends thought</CardTitle>
        {avg != null && (
          <span className="flex items-center gap-2 text-sm text-ink-muted">
            <Stars rating={avg * 2} />
            {avg} from {rated}
          </span>
        )}
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        {moods.length > 0 && <p className="text-sm text-ink-muted">Mostly {moods.join(", ")}</p>}
        <ul className="flex flex-col divide-y divide-line">
          {reviews.map((r) => (
            <li key={r.user_id} className="flex gap-3 py-4 first:pt-0">
              <Avatar name={r.profile?.display_name ?? "Reader"} src={r.profile?.avatar_url} size="sm" />
              <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
                  {r.profile ? (
                    <Link href={`/people/${r.profile.username}`} className="font-medium hover:text-accent">
                      {r.profile.display_name}
                    </Link>
                  ) : (
                    <span className="font-medium">A reader</span>
                  )}
                  {r.rating != null && <Stars rating={r.rating} />}
                  {r.status === "did_not_finish" && <Badge>Didn&apos;t finish</Badge>}
                </div>
                {(r.moods.length > 0 || r.pace) && (
                  <p className="text-xs text-ink-faint first-letter:uppercase">{[...r.moods, r.pace && `${r.pace} pace`].filter(Boolean).join(" · ")}</p>
                )}
                {r.review &&
                  (r.review_has_spoilers ? (
                    <details className="text-sm text-ink-muted">
                      <summary className="cursor-pointer text-ink-faint hover:text-ink">Contains spoilers. Show review</summary>
                      <p className="mt-2 whitespace-pre-line">{displayText(r.review, filterProfanity)}</p>
                    </details>
                  ) : (
                    <p className="text-sm whitespace-pre-line text-ink-muted">{displayText(r.review, filterProfanity)}</p>
                  ))}
                {r.review && (
                  <div className="-ml-3">
                    <ReportButton subjectType="user" subjectId={r.user_id} label="Report review" />
                  </div>
                )}
              </div>
            </li>
          ))}
        </ul>
      </CardBody>
    </Card>
  );
}

export default async function BookPage({ params, searchParams }: PageProps<"/books/[bookId]">) {
  const { bookId } = await params;
  const { was } = await searchParams;
  const [page, timeZone, me, settings, chapterData, collections] = await Promise.all([
    getBookPage(bookId),
    getViewerTimeZone(),
    getMyProfile(),
    getMySettings(),
    getBookChapters(bookId),
    getMyCollections(),
  ]);
  if (!page) notFound();
  const { book, shelf, events, clubReads, nextMeeting, reviews, series, comic } = page;
  const filterProfanity = me?.filter_profanity ?? true;
  // Added from search when it was already in the library: say where it moved.
  const shelvedNotice = shelveNotice(typeof was === "string" ? was : null, shelf?.status);

  const today = dayKey(new Date(), timeZone);
  const estimate =
    shelf?.status === "reading"
      ? estimateFinish(
          events.map((e) => ({ percent: e.percent, createdAt: e.created_at })),
          {
            percent: shelf.progress_percent,
            format: shelf.format,
            pages: shelf.total_pages ?? book.page_count,
            seconds: shelf.total_seconds,
            startedOn: shelf.started_on,
          },
          today,
          timeZone,
        )
      : null;
  const finish = estimate ? describeFinish(estimate, today) : null;
  const meetingDay = nextMeeting ? dayKey(nextMeeting.starts_at, timeZone) : null;
  const atMeeting = estimate && meetingDay && shelf ? projectedPercent(estimate, shelf.progress_percent, today, meetingDay) : null;
  const meetingLabel = nextMeeting
    ? new Intl.DateTimeFormat("en-US", { timeZone, weekday: "short", month: "short", day: "numeric" }).format(new Date(nextMeeting.starts_at))
    : null;

  return (
    <>
      <CoverBackdrop book={book} />
      <div className="flex flex-col gap-6 pb-8 sm:flex-row sm:items-end">
        <div className="flex w-32 flex-col items-center gap-1.5">
          <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-32" priority />
          {shelf && (
            <Link href={`/books/${book.id}/cover`} className="text-xs font-medium text-ink-muted hover:text-ink">
              Choose cover art
            </Link>
          )}
        </div>
        <div className="flex flex-col gap-2">
          {comic && (
            <div>
              <Badge tone="accent">{COMIC_KIND_LABEL[comic.kind]}</Badge>
            </div>
          )}
          <h1 className="font-display text-3xl font-semibold tracking-tight sm:text-4xl">{book.title}</h1>
          {book.subtitle && <p className="text-ink-muted">{book.subtitle}</p>}
          <p className="text-ink-muted">
            {[book.authors.join(", "), book.published_year, book.page_count && `${book.page_count} pages`]
              .filter(Boolean)
              .join(" · ")}
          </p>
          {series && <SeriesLine series={series} comic={comic} />}
          {clubReads.length > 0 && (
            <div className="flex flex-wrap gap-2">
              {clubReads.map((cr) => (
                <Link key={cr.id} href={`/clubs/${cr.club.id}`}>
                  <Badge tone="accent">{cr.club.name}</Badge>
                </Link>
              ))}
            </div>
          )}
        </div>
      </div>

      {shelvedNotice && (
        <Alert tone="success" className="mb-4">
          {shelvedNotice}
        </Alert>
      )}
      {!shelf ? (
        <Card>
          <CardBody>
            <EmptyState
              title="Not in your library"
              action={<AddToLibrary bookId={book.id} />}
            >
              Add it to log your progress, however you&apos;re reading it, or to your history if you&apos;ve already read it.
            </EmptyState>
          </CardBody>
        </Card>
      ) : null}
      {!shelf ? (
        <div className="mt-6 flex flex-col gap-6">
          <FriendsReviews reviews={reviews} filterProfanity={filterProfanity} />
          <Suspense fallback={null}>
            <WhatReadersSay bookId={book.id} />
          </Suspense>
        </div>
      ) : (
        <div className="grid gap-6 lg:grid-cols-[2fr_1fr]">
          <div className="flex flex-col gap-6">
            <Card id="log" className="scroll-mt-24">
              <CardHeader>
                <CardTitle>Your progress</CardTitle>
                <Badge tone={shelf.status === "finished" ? "success" : "neutral"}>{STATUS_LABEL[shelf.status]}</Badge>
              </CardHeader>
              <CardBody className="flex flex-col gap-5">
                <div className="flex flex-col gap-2">
                  <div className="flex items-baseline justify-between text-sm">
                    <span className="font-medium">{describeProgress(shelf.format, shelf.progress_percent)}</span>
                    <span className="text-ink-faint">
                      {shelf.started_on && `Started ${dateFmt.format(new Date(shelf.started_on))}`}
                      {shelf.finished_on && ` · finished ${dateFmt.format(new Date(shelf.finished_on))}`}
                    </span>
                  </div>
                  <ProgressBar value={shelf.progress_percent} label={`${book.title} progress`} />
                  {estimate && (
                    <p className="text-sm text-ink-muted">
                      {estimate.remaining}
                      {finish ? ` · ${finish}` : estimate.percentPerDay == null ? " · log a couple of times to see when you'll finish" : ""}
                    </p>
                  )}
                  {nextMeeting && shelf.status === "reading" && (
                    <p className="text-sm text-ink-muted">
                      <Link href={`/clubs/${nextMeeting.club_id}/meetings/${nextMeeting.id}`} className="font-medium text-ink hover:text-accent">
                        {nextMeeting.title}
                      </Link>{" "}
                      is {meetingLabel}.{" "}
                      {atMeeting == null
                        ? null
                        : atMeeting >= 100
                          ? "At your pace you'll have finished by then."
                          : `At your pace you'll be about ${atMeeting}% through.`}
                    </p>
                  )}
                </div>
                <ProgressLogger
                  shelf={shelf}
                  bookPageCount={book.page_count}
                  progressUnit={settings.progress_unit}
                  chapters={chapterData.chapters}
                  bookAudioSeconds={chapterData.lists.audioSeconds}
                  lastPage={events.find((e) => e.page != null)?.page ?? null}
                />
              </CardBody>
            </Card>

            <Card id="review" className="scroll-mt-24">
              <CardHeader>
                <CardTitle>{shelf.status === "finished" || shelf.status === "did_not_finish" ? "Your review" : "Rate it so far"}</CardTitle>
                {shelf.rating != null && <span className="text-sm text-ink-muted">{formatStars(shelf.rating)}</span>}
              </CardHeader>
              <CardBody>
                {shelf.status === "finished" || shelf.status === "did_not_finish" || shelf.rating != null || shelf.review ? (
                  <ReviewForm shelfId={shelf.id} bookId={book.id} initial={shelf} offerRemoveBook={shelf.status === "finished"} />
                ) : (
                  <details>
                    <summary className="cursor-pointer text-sm text-ink-muted hover:text-ink">
                      You can rate and review once you finish, or now if you&apos;d like.
                    </summary>
                    <div className="mt-5">
                      <ReviewForm shelfId={shelf.id} bookId={book.id} initial={shelf} />
                    </div>
                  </details>
                )}
              </CardBody>
            </Card>

            <FriendsReviews reviews={reviews} filterProfanity={filterProfanity} />

            <Suspense fallback={null}>
              <WhatReadersSay bookId={book.id} />
            </Suspense>

            <Card>
              <CardHeader>
                <CardTitle>History</CardTitle>
              </CardHeader>
              <CardBody>
                {events.length === 0 ? (
                  <p className="text-sm text-ink-muted">Your log entries will show up here.</p>
                ) : (
                  <ol className="flex flex-col divide-y divide-line">
                    {events.map((e) => (
                      <li key={e.id} className="flex items-start justify-between gap-4 py-3">
                        <div className="flex flex-col gap-0.5">
                          <span className="text-sm font-medium">
                            {describeEvent(e)}
                            {(e.page != null || e.position_seconds != null) && (
                              <span className="text-ink-faint"> · {Math.floor(e.percent)}%</span>
                            )}
                          </span>
                          {e.chapter_label && <span className="text-xs text-ink-faint">{e.chapter_label}</span>}
                          {e.note && <p className="text-sm text-ink-muted">{e.note}</p>}
                        </div>
                        <span className="flex items-center gap-1 text-xs text-ink-faint">
                          <time dateTime={e.created_at}>{dateFmt.format(new Date(e.created_at))}</time>
                          <form action={deleteProgressEventAction}>
                            <input type="hidden" name="eventId" value={e.id} />
                            <input type="hidden" name="bookId" value={book.id} />
                            <Button type="submit" size="sm" variant="ghost" aria-label="Delete this entry">
                              Undo
                            </Button>
                          </form>
                        </span>
                      </li>
                    ))}
                  </ol>
                )}
              </CardBody>
            </Card>
          </div>

          <div className="flex flex-col gap-6">
            <Card>
              <CardHeader>
                <CardTitle>Spoiler shield</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-3 text-sm text-ink-muted">
                <p>
                  {shelf.spoiler_shield
                    ? "On. Club discussion past your position stays hidden until you catch up."
                    : "Off. You'll see all club discussion for this book, including what's ahead of you."}
                </p>
                <form action={updateShelfAction}>
                  <input type="hidden" name="shelfId" value={shelf.id} />
                  <input type="hidden" name="bookId" value={book.id} />
                  <input type="hidden" name="spoilerShield" value={shelf.spoiler_shield ? "off" : "on"} />
                  <Button type="submit" size="sm" variant="secondary">
                    {shelf.spoiler_shield ? "Turn off" : "Turn on"}
                  </Button>
                </form>
              </CardBody>
            </Card>

            <Card>
              <CardHeader>
                <CardTitle>Chapters</CardTitle>
              </CardHeader>
              <CardBody>
                <ChaptersPanel
                  bookId={book.id}
                  searchHint={[book.title, book.authors[0]].filter(Boolean).join(" ")}
                  lists={chapterData.lists}
                  textSource={chapterData.textSource}
                  audioSource={chapterData.audioSource}
                  audibleAsin={chapterData.audibleAsin}
                  totalPages={shelf.total_pages ?? book.page_count}
                />
              </CardBody>
            </Card>

            <Card>
              <CardHeader>
                <CardTitle>Your shelves</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-2">
                {collections.length === 0 && (
                  <p className="text-sm text-ink-muted">Group books your way, like Favorites or Cozy fantasy. Friends see them on your profile.</p>
                )}
                {collections.length > 0 && (
                  <ul className="flex flex-wrap gap-2">
                    {collections.map((c) => {
                      const on = c.entryIds.includes(shelf.id);
                      return (
                        <li key={c.id}>
                          <form action={toggleShelfBookAction}>
                            <input type="hidden" name="shelfId" value={c.id} />
                            <input type="hidden" name="entryId" value={shelf.id} />
                            <input type="hidden" name="bookId" value={book.id} />
                            <input type="hidden" name="on" value={on ? "false" : "true"} />
                            <Button
                              type="submit"
                              size="sm"
                              variant={on ? "primary" : "secondary"}
                              aria-pressed={on}
                              aria-label={on ? `Take off ${c.name}` : `Put on ${c.name}`}
                            >
                              {on ? "✓ " : "+ "}
                              {c.name}
                            </Button>
                          </form>
                        </li>
                      );
                    })}
                  </ul>
                )}
                <NewShelfForm entryId={shelf.id} bookId={book.id} compact />
              </CardBody>
            </Card>

            <ComicCard bookId={book.id} comic={comic} position={series?.series_position ?? null} />

            <Card>
              <CardHeader>
                <CardTitle>Library</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-2">
                {shelf.status === "finished" ? (
                  <FinishedEarlierForm shelfId={shelf.id} bookId={book.id} label="Change finish date" current={shelf.finished_on} />
                ) : (
                  <>
                    <form action={updateShelfAction}>
                      <input type="hidden" name="shelfId" value={shelf.id} />
                      <input type="hidden" name="bookId" value={book.id} />
                      <input type="hidden" name="status" value="finished" />
                      <input type="hidden" name="finishedWhen" value="today" />
                      <Button type="submit" size="sm" variant="ghost" className="w-full justify-start">
                        {comic?.kind === "issue" ? "Read it today" : "Finished it today"}
                      </Button>
                    </form>
                    <FinishedEarlierForm shelfId={shelf.id} bookId={book.id} label="Read it before" current={null} />
                  </>
                )}
                {(["reading", "want_to_read", "did_not_finish"] as const)
                  .filter((s) => s !== shelf.status)
                  .map((s) => (
                    <form key={s} action={updateShelfAction}>
                      <input type="hidden" name="shelfId" value={shelf.id} />
                      <input type="hidden" name="bookId" value={book.id} />
                      <input type="hidden" name="status" value={s} />
                      <Button type="submit" size="sm" variant="ghost" className="w-full justify-start">
                        Move to {STATUS_LABEL[s].toLowerCase()}
                      </Button>
                    </form>
                  ))}
                <SeriesFixForm shelf={shelf} book={book} />
                <form action={removeFromShelfAction}>
                  <input type="hidden" name="shelfId" value={shelf.id} />
                  <Button type="submit" size="sm" variant="ghost" className="w-full justify-start text-danger">
                    Remove from library
                  </Button>
                </form>
              </CardBody>
            </Card>
          </div>
        </div>
      )}
    </>
  );
}

/**
 * Finish a book read before it was shelved (or fix a finish date): pick the date, or leave
 * it empty if you don't remember. Counts toward that year's books, and no reading time.
 */
function FinishedEarlierForm({
  shelfId,
  bookId,
  label,
  current,
}: {
  shelfId: string;
  bookId: string;
  label: string;
  current: string | null;
}) {
  return (
    <details className="group rounded-xl">
      <summary className="flex h-9 cursor-pointer list-none items-center rounded-xl px-3 text-sm font-medium text-ink hover:bg-surface-sunken">
        {label}
      </summary>
      <form action={updateShelfAction} className="mt-2 flex flex-col gap-2 px-3 pb-2">
        <input type="hidden" name="shelfId" value={shelfId} />
        <input type="hidden" name="bookId" value={bookId} />
        <input type="hidden" name="status" value="finished" />
        <input type="hidden" name="finishedWhen" value="earlier" />
        <label className="flex flex-col gap-1 text-sm text-ink-muted">
          Finished on
          <Input type="date" name="finishedOn" defaultValue={current ?? ""} max={todayIso()} className="h-10" />
        </label>
        <p className="text-xs text-ink-faint">
          Leave it empty if you don&apos;t remember. Books read before you shelved them don&apos;t add to your time read.
        </p>
        <Button type="submit" size="sm" variant="secondary">
          Save
        </Button>
      </form>
    </details>
  );
}

/**
 * Which series your copy belongs to, for sorting the Library by series. Fixes a wrong or
 * missing series for your copy only; the book stays the same for everyone else.
 */
function SeriesFixForm({ shelf, book }: { shelf: ShelfEntry; book: BookRow }) {
  const placement = seriesOf({ ...shelf, book });
  const custom = shelf.series_name != null;
  const current = placement
    ? `${placement.position != null ? `Book ${placement.position} in ` : ""}${placement.name}${placement.confirmed ? "" : " (guessed from the title)"}`
    : "Not in a series";
  const hidden = (
    <>
      <input type="hidden" name="shelfId" value={shelf.id} />
      <input type="hidden" name="bookId" value={book.id} />
    </>
  );
  return (
    <details className="group rounded-xl">
      <summary className="flex h-9 cursor-pointer list-none items-center rounded-xl px-3 text-sm font-medium text-ink hover:bg-surface-sunken">
        Series…
      </summary>
      <div className="mt-2 flex flex-col gap-3 px-3 pb-2">
        <p className="text-sm text-ink-muted">{current}</p>
        <form action={setSeriesAction} className="flex flex-col gap-2">
          {hidden}
          <input type="hidden" name="mode" value="set" />
          <label className="flex flex-col gap-1 text-sm text-ink-muted">
            Series
            <Input name="seriesName" defaultValue={placement?.name ?? ""} maxLength={120} placeholder="The Stormlight Archive" className="h-10" required />
          </label>
          <label className="flex flex-col gap-1 text-sm text-ink-muted">
            Number in the series
            <Input name="seriesPosition" inputMode="decimal" defaultValue={placement?.position ?? ""} placeholder="3" className="h-10" />
          </label>
          <Button type="submit" size="sm" variant="secondary">
            Save
          </Button>
        </form>
        <div className="flex flex-wrap gap-1">
          {placement && (
            <form action={setSeriesAction}>
              {hidden}
              <input type="hidden" name="mode" value="none" />
              <Button type="submit" size="sm" variant="ghost">
                Not in a series
              </Button>
            </form>
          )}
          {custom && (
            <form action={setSeriesAction}>
              {hidden}
              <input type="hidden" name="mode" value="reset" />
              <Button type="submit" size="sm" variant="ghost">
                Use the book&apos;s details
              </Button>
            </form>
          )}
        </div>
        <p className="text-xs text-ink-faint">Only changes your copy, for sorting your Library by series.</p>
      </div>
    </details>
  );
}

/** Tomorrow in UTC, so a reader ahead of UTC can still pick their today. */
function todayIso() {
  const d = new Date();
  d.setUTCDate(d.getUTCDate() + 1);
  return d.toISOString().slice(0, 10);
}

/**
 * Comic details: catching up on the run (issues from Metron), and saying what kind of
 * comic a book is (any book: a graphic novel found by ISBN, say).
 */
function ComicCard({ bookId, comic, position }: { bookId: string; comic: BookComic | null; position: number | null }) {
  const canSetKind = !comic || (!comic.metron_series_id && comic.added_by_me);
  if (!comic?.metron_series_id && !canSetKind) return null;
  return (
    <Card>
      <CardHeader>
        <CardTitle>{comic ? "Comic" : "Is it a comic?"}</CardTitle>
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        {comic?.metron_series_id && comic.kind === "issue" && (
          <CatchUpForm bookId={bookId} defaultThrough={position != null && position > 1 ? Math.ceil(position) - 1 : null} />
        )}
        {canSetKind && (
          <form action={setComicKindAction} className="flex flex-wrap items-center gap-2">
            <input type="hidden" name="bookId" value={bookId} />
            <select
              name="kind"
              defaultValue={comic?.kind ?? "graphic_novel"}
              aria-label="Kind of comic"
              className="h-10 rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink"
            >
              {COMIC_KINDS.map((k) => (
                <option key={k} value={k}>
                  {COMIC_KIND_LABEL[k]}
                </option>
              ))}
            </select>
            <Button type="submit" size="sm" variant="secondary">
              {comic ? "Change" : "Mark as comic"}
            </Button>
          </form>
        )}
        {comic?.metron_series_id && (
          <p className="text-xs text-ink-muted">
            Comic details from{" "}
            <a href="https://metron.cloud" target="_blank" rel="noreferrer" className="underline">
              Metron
            </a>
            .
          </p>
        )}
      </CardBody>
    </Card>
  );
}

function SeriesLine({ series, comic }: { series: BookSeries; comic: BookComic | null }) {
  const label =
    comic && series.series_name
      ? `${comicLabel(comic.kind, comic.issue_number) ?? COMIC_KIND_LABEL[comic.kind]} of ${series.series_name}`
      : describeSeries(series);
  const url = hardcoverSeriesUrl(series.series_slug);
  return (
    <div className="flex flex-col gap-2">
      <p className="text-sm text-ink-muted">
        {label}
        {url && (
          <>
            {" · "}
            <a href={url} target="_blank" rel="noreferrer" className="underline underline-offset-2 hover:text-ink">
              Series on Hardcover
            </a>
          </>
        )}
      </p>
      {series.siblings.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {series.siblings.map((b) => (
            <Link key={b.id} href={`/books/${b.id}`} title={b.title}>
              <Badge>
                {comic ? b.title : `${b.series_position != null ? `#${b.series_position} ` : ""}${b.title}`}
              </Badge>
            </Link>
          ))}
        </div>
      )}
    </div>
  );
}
