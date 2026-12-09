import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Badge } from "@/components/ui/badge";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { ProgressBar } from "@/components/ui/progress";
import { describeProgress, formatDuration } from "@/domain/progress";
import { dayKey, describeFinish, estimateFinish, projectedPercent } from "@/domain/stats";
import { getBookPage, type ProgressEventRow, type ShelfStatus } from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { deleteProgressEventAction, removeFromShelfAction, shelveBookAction, updateShelfAction } from "../actions";
import { ProgressLogger } from "./progress-logger";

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

export default async function BookPage({ params }: PageProps<"/books/[bookId]">) {
  const { bookId } = await params;
  const [page, timeZone] = await Promise.all([getBookPage(bookId), getViewerTimeZone()]);
  if (!page) notFound();
  const { book, shelf, events, clubReads, nextMeeting } = page;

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
      <div className="flex flex-col gap-6 pb-8 sm:flex-row sm:items-end">
        <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-32" />
        <div className="flex flex-col gap-2">
          <h1 className="font-display text-3xl font-semibold tracking-tight sm:text-4xl">{book.title}</h1>
          {book.subtitle && <p className="text-ink-muted">{book.subtitle}</p>}
          <p className="text-ink-muted">
            {[book.authors.join(", "), book.published_year, book.page_count && `${book.page_count} pages`]
              .filter(Boolean)
              .join(" · ")}
          </p>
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

      {!shelf ? (
        <Card>
          <CardBody>
            <EmptyState
              title="Not on your shelf"
              action={
                <form action={shelveBookAction}>
                  <input type="hidden" name="bookId" value={book.id} />
                  <Button type="submit">Start reading</Button>
                </form>
              }
            >
              Add it to log your progress, however you&apos;re reading it.
            </EmptyState>
          </CardBody>
        </Card>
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
                <ProgressLogger shelf={shelf} bookPageCount={book.page_count} />
              </CardBody>
            </Card>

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
                            {describeEvent(e)} <span className="text-ink-faint">· {Math.floor(e.percent)}%</span>
                          </span>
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
                <CardTitle>Shelf</CardTitle>
              </CardHeader>
              <CardBody className="flex flex-col gap-2">
                {(["reading", "want_to_read", "finished", "did_not_finish"] as const)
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
                <form action={removeFromShelfAction}>
                  <input type="hidden" name="shelfId" value={shelf.id} />
                  <Button type="submit" size="sm" variant="ghost" className="w-full justify-start text-danger">
                    Remove from shelf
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
