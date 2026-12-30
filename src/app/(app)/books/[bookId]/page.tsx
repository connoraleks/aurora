import type { Metadata } from "next";
import { Chevron } from "@/components/ui/menu-icons";
import { BookFriendsRow } from "@/components/friend-notes-sections";
import { buddiesHidingReviews, getBookFriendNotes } from "@/lib/friend-notes";
import { getFriendsLending, getMyBorrowing, getMyLending } from "@/lib/lending";
import { BorrowedCard, LendRow } from "@/components/lending-sections";
import { preload } from "@/lib/preload";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { after } from "next/server";
import { Suspense, type ComponentProps } from "react";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { FinishByForm } from "@/components/finish-by";
import { BookSpeedLines, FlagIcon } from "@/components/finish-times";
import { FinishWatcher } from "@/components/finish-moment";
import type { RacePerson } from "@/components/race-line";
import { MoreLikeBook } from "@/components/more-like-book";
import { ShareBookMenu } from "@/components/share-book-menu";
import { SharePictureButton } from "@/components/share-picture";
import { shareCardFileName } from "@/domain/share-card-files";
import { NewShelfForm } from "@/components/shelf-forms";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { AuthorLinks } from "@/components/author-links";
import { BookCover } from "@/components/ui/book-cover";
import { BookPageCover } from "@/components/cover-morph";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/field";
import { PendingButton } from "@/components/ui/pending-button";
import { ProgressBar } from "@/components/ui/progress";
import { chapterCount } from "@/domain/chapters";
import { tagsLine } from "@/domain/book-tags";
import { coverIdFromUrl } from "@/domain/covers";
import { COMIC_KIND_LABEL, collectsReadLine, comicLabel, type CollectsProgress } from "@/domain/comics";
import { finishPlan, planDate } from "@/domain/finish-by";
import { courseLine, finishedLines, paceNote } from "@/domain/finish-times";
import { gcdIssueUrl } from "@/domain/gcd";
import { describeSeries, hardcoverSeriesUrl } from "@/domain/hardcover";
import { describeProgress, formatDuration, wholePercent } from "@/domain/progress";
import { shelveNotice } from "@/domain/shelve";
import { dayKey, describeFinish, estimateFinish, projectedPercent } from "@/domain/stats";
import { getBookDetails, getBookPeople, loadChapterCount } from "@/lib/book-details";
import { largeCoverArt } from "@/lib/cover-art";
import { cn } from "@/lib/cn";
import {
  getBookChapters,
  getBookPage,
  getBookReviewCards,
  getClubCards,
  getClubRace,
  getMyCollections,
  getMyProfile,
  getMySettings,
  type BookComic,
  type BookPage as BookPageData,
  type BookRow,
  type BookSeries,
  type ShelfEntry,
  type ShelfStatus,
} from "@/lib/data";
import { loadMyTags } from "@/lib/book-tags";
import { loadPrivateBookIds } from "@/lib/private-books";
import { getMyDailyAverage, getMyFinishGoal } from "@/lib/finish-by";
import { loadMyFinishMoment } from "@/lib/finish-moment";
import { getFinishTimes, getMyReadingSpeeds } from "@/lib/finish-times";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { toggleShelfBookAction } from "../../shelf/actions";
import { removeFromShelfAction, undoShelfMoveAction, updateShelfAction } from "../actions";
import { AddToLibrary } from "./add-to-library";
import { ChaptersPanel } from "./chapters-panel";
import { CatchUpForm } from "./comic-panel";
import { Popover } from "@/components/ui/popover";
import { SaveForm } from "@/components/ui/save-form";
import { GetACopyCard } from "./get-a-copy";
import { ProgressLogger } from "./progress-logger";
import { StartTimerButton } from "./start-timer";
import { getMyReadingTimer } from "@/lib/reading-timer";
import { timerElapsedSeconds, timerMinutes } from "@/domain/reading-timer";
import { inTime } from "@/domain/wait";
import { formatCount } from "@/domain/words";
import { MORE_ICON, MoreControlRow, MoreList, MoreRow, MoreRowLoading } from "./more-list";
import { AboutCard, HeroGenres, HeroPeople, HeroRating, HighlightsRow, PeopleCard, QuotesRow, ReadingLogRow, Section, preloadBookSections, type ClubContext } from "./sections";
import { LogPanel, ReviewPanel } from "./state-panels";
import { TagsEditor } from "./tags-row";

export const metadata: Metadata = { title: "Book" };

const STATUS_LABEL: Record<ShelfStatus, string> = {
  want_to_read: "Want to read",
  reading: "Reading",
  finished: "Finished",
  did_not_finish: "Did not finish",
};

const dateFmt = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
const thisYearFmt = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", timeZone: "UTC" });
/** "Dec 13", with the year only when it isn't this one. `today` is the reader's YYYY-MM-DD. */
const day = (date: string, today: string) => (date.slice(0, 4) === today.slice(0, 4) ? thisYearFmt : dateFmt).format(new Date(`${date}T00:00:00Z`));

/** A row of the ••• menu or the status menu. */
const menuItem =
  "flex w-full items-center gap-3 rounded-lg px-3 py-2 text-left text-sm font-medium text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2 disabled:opacity-(--faded)";
const chip =
  "inline-flex h-8 items-center gap-1.5 rounded-full border border-line bg-surface px-3 text-sm font-medium whitespace-nowrap text-ink hover:border-line-strong";

interface Facts {
  year: number | null;
  pages: number | null;
  chapters: number | null;
  audioSeconds: number | null;
}

/** "2021 · 496 pages · 32 chapters · 16h 10m audio", with what's known. */
function FactsLine({ year, pages, chapters, audioSeconds }: Facts) {
  const facts = [
    year,
    pages && `${formatCount(pages)} pages`,
    chapters && `${chapters} ${chapters === 1 ? "chapter" : "chapters"}`,
    audioSeconds && `${formatDuration(audioSeconds)} audio`,
  ].filter(Boolean);
  return facts.length > 0 && <p className="text-sm text-ink-faint">{facts.join(" · ")}</p>;
}

/** The same line once the book's first visit has looked its audiobook up. */
async function HeroFacts({ bookId, known }: { bookId: string; known: Facts }) {
  const details = await getBookDetails(bookId);
  if (details?.audioLookup !== "found") return <FactsLine {...known} />;
  return <FactsLine {...known} audioSeconds={details.audioSeconds} chapters={await loadChapterCount(await createClient(), bookId)} />;
}

/** What you and your friends have sent each other about this book, and buddy reads of it. */
async function FriendsCard({ bookId, viewerId, filterProfanity }: { bookId: string; viewerId: string; filterProfanity: boolean }) {
  const notes = await getBookFriendNotes(bookId);
  return <BookFriendsRow bookId={bookId} notes={notes} viewerId={viewerId} filterProfanity={filterProfanity} />;
}

/**
 * One book, in four cards. A compact header (cover beside the title, genres, rating,
 * friends), then where you are with it and what to do next, what it's about (with what
 * readers say folded in), your people, and "More": quotes, shelves, chapters, the spoiler
 * shield, where to get a copy and your reading log, one row each. The same layout as
 * BookDetailView in the iPhone app.
 */
export default async function BookPage({ params, searchParams }: PageProps<"/books/[bookId]">) {
  const { bookId } = await params;
  // `timer=start`: the app icon's "Start timer" shortcut (shortcutTarget).
  const { was, rate, timer: startTimer } = await searchParams;
  const [page, timeZone, me, settings, chapterData, collections, myTags, finishMoment, timer, isPrivate, finishGoal] = await Promise.all([
    getBookPage(bookId),
    getViewerTimeZone(),
    getMyProfile(),
    getMySettings(),
    getBookChapters(bookId),
    getMyCollections(),
    // Your own tags, for the Tags row (none while the table isn't deployed yet).
    createClient().then(loadMyTags),
    // What plays when you finish a book (the stamp while the setting isn't deployed yet).
    loadMyFinishMoment(),
    // The reading timer (the layout reads the same row once per request).
    getMyReadingTimer(),
    // Whether you keep this book to yourself (shared while the column isn't deployed yet).
    privateCopy(bookId),
    // The day you want to finish it by, if you picked one.
    getMyFinishGoal(bookId),
    // Nothing to collect from these two. They start the reads the cards further down wait
    // on (by book id alone), so those run beside the page's own instead of a round later.
    preloadBookSections(bookId),
    preload(getBookFriendNotes(bookId)),
    preload(getFinishTimes(bookId)),
    preload(Promise.all([getMyLending(), getMyBorrowing(), getFriendsLending(bookId)])),
  ]);
  if (!page) notFound();
  // An old link to an entry that was joined into another one.
  if (page.mergedInto) redirect(`/books/${page.mergedInto}`);
  const { book, shelf, events, clubReads, nextMeeting, reviews, series, comic, collects } = page;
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
  const onTheWay = shelf?.status === "reading" || shelf?.status === "want_to_read";
  const copy = shelf && {
    percent: shelf.progress_percent,
    format: shelf.format,
    pages: shelf.total_pages ?? book.page_count,
    seconds: shelf.total_seconds,
  };
  // With a day picked, the card says what that takes instead of when you'd finish at your pace.
  const plan = copy && finishGoal ? finishPlan(copy, finishGoal.finishBy, today, null) : null;
  const meetingDay = nextMeeting ? dayKey(nextMeeting.starts_at, timeZone) : null;
  const atMeeting = estimate && meetingDay && shelf ? projectedPercent(estimate, shelf.progress_percent, today, meetingDay) : null;
  const meetingNote = atMeeting == null ? null : atMeeting >= 100 ? "you'll have finished by then" : `you'll be about ${atMeeting}% in`;

  const audioSeconds = chapterData.lists.audioSeconds;
  const chapters = chapterCount(chapterData.chapters.map((c) => c.title));
  const facts: Facts = { year: book.published_year, pages: book.page_count, chapters, audioSeconds };
  const finished =
    shelf?.status === "finished"
      ? finishedLines(
          shelf.started_on,
          shelf.finished_on,
          events.map((e) => dayKey(e.created_at, timeZone)),
          today,
        )
      : null;
  const viewer: RacePerson | null = me ? { id: me.id, username: me.username, display_name: me.display_name, avatar_url: me.avatar_url } : null;

  // Where to get the book: a short card right under what it's about until the reader has
  // started it, then a row in "More". A comic only has what friends would lend.
  const copyFirst = !shelf || shelf.status === "want_to_read";
  const tagsHere = shelf ? (myTags.byEntry[shelf.id] ?? []) : [];
  const onShelves = shelf ? collections.filter((c) => c.entryIds.includes(shelf.id)).map((c) => c.name) : [];
  // Timing this book: the log form fills in the time read, and saving it ends the timer.
  const timingThis = !!shelf && timer?.userBookId === shelf.id;
  // eslint-disable-next-line react-hooks/purity -- the time read when the page loads, once per request.
  const timedMinutes = timingThis && timer ? timerMinutes(timerElapsedSeconds(timer, Date.now())) : null;

  return (
    <>
      <CoverBackdrop book={book} />
      {shelf && (
        // Plays the reader's finish moment when this copy is finished while the page is open.
        <FinishWatcher status={shelf.status} finishedOn={shelf.finished_on} today={today} issue={comic?.kind === "issue"} style={finishMoment} title={book.title} />
      )}
      <div className="mb-3 flex items-center justify-end gap-2">
        <ShareBookMenu bookId={book.id} title={book.title} />
        {shelf && <MoreMenu shelf={shelf} book={book} />}
      </div>

      <div className="flex flex-col gap-5 lg:flex-row lg:items-start lg:gap-8">
        <div className="flex flex-col gap-4 lg:sticky lg:top-28 lg:w-[23.5rem] lg:shrink-0">
          <header className="flex items-start gap-4">
            <Cover book={book} editable={!!shelf} />
            <div className="flex min-w-0 flex-1 flex-col gap-1.5">
              {comic ? (
                <div>
                  <Badge tone="accent">{COMIC_KIND_LABEL[comic.kind]}</Badge>
                </div>
              ) : (
                // Holds its line while the genres load, so the title doesn't jump.
                <Suspense fallback={<div className="h-7" />}>
                  <HeroGenres bookId={book.id} />
                </Suspense>
              )}
              <h1 className="font-display text-2xl leading-tight font-semibold tracking-tight [text-wrap:balance] sm:text-3xl">{book.title}</h1>
              {book.subtitle && <p className="text-sm text-ink-muted">{book.subtitle}</p>}
              {book.authors.length > 0 && (
                <p className="text-[15px] text-ink-muted">
                  {comic ? book.authors.join(", ") : <AuthorLinks authors={book.authors} />}
                </p>
              )}
              <Suspense fallback={<FactsLine {...facts} />}>
                <HeroFacts bookId={book.id} known={facts} />
              </Suspense>
              {shelf && isPrivate && (
                <p className="flex items-center gap-1.5 text-sm font-medium text-ink-muted">
                  <LockIcon />
                  Private: only you see this book
                </p>
              )}
              {tagsHere.length > 0 && (
                // Your own tags as small ribbons (only you see them); one opens the Library on its books.
                <ul aria-label="Your tags" className="flex flex-wrap gap-1.5 pt-0.5">
                  {tagsHere.map((tag) => (
                    <li key={tag}>
                      <Link
                        href={`/shelf?tag=${encodeURIComponent(tag)}`}
                        className="inline-flex h-7 items-center rounded-l-[3px] rounded-r-full border border-l-[3px] border-line border-l-accent bg-surface pr-2.5 pl-2 text-xs font-medium text-ink hover:text-accent"
                      >
                        {tag}
                      </Link>
                    </li>
                  ))}
                </ul>
              )}
              <div className="flex min-h-6 flex-wrap items-center gap-x-3 gap-y-1.5 pt-0.5">
                <Suspense fallback={null}>
                  <HeroRating bookId={book.id} />
                </Suspense>
                <Suspense fallback={null}>
                  <HeroPeople bookId={book.id} />
                </Suspense>
              </div>
            </div>
          </header>

          {shelvedNotice && <Alert tone="success">{shelvedNotice}</Alert>}

          {shelf ? (
            <StateCard
              shelf={shelf}
              book={book}
              comic={comic}
              estimate={estimate}
              finish={plan && finishGoal ? `${plan.perDayText} to finish by ${planDate(finishGoal.finishBy, today)}` : estimate ? describeFinish(estimate, today) : null}
              finished={finished}
              viewerId={me?.id ?? null}
              today={today}
              lastEvent={events[0] ?? null}
              audioSeconds={audioSeconds}
              reviewOpen={rate != null}
              timer={timingThis ? "this" : timer ? "other" : "none"}
              // The app icon's "Start timer" shortcut; a timer already running is left alone.
              startsTimer={startTimer === "start" && !timer}
              isPrivate={isPrivate}
            >
              <ProgressLogger
                timing={timingThis}
                timedMinutes={timedMinutes}
                shelf={shelf}
                bookPageCount={book.page_count}
                progressUnit={settings.progress_unit}
                chapters={chapterData.chapters}
                bookAudioSeconds={audioSeconds}
                lastPage={events.find((e) => e.page != null)?.page ?? null}
                searchHint={[book.title, book.authors[0]].filter(Boolean).join(" ")}
              />
            </StateCard>
          ) : (
            <Card className="flex flex-col items-center gap-3 p-card text-center">
              <AddToLibrary bookId={book.id} />
              <p className="text-xs text-ink-faint">
                Add it to log your progress, however you&apos;re reading it, or to your history if you&apos;ve already read it.
              </p>
            </Card>
          )}

          <Suspense fallback={null}>
            <BorrowedCard bookId={book.id} today={today} />
          </Suspense>
        </div>

        {/* Columns, not a grid: cards keep this order on a phone and pack tightly when there's room for two. */}
        <div className="min-w-0 flex-1 gap-5 *:mb-5 *:break-inside-avoid min-[640px]:columns-2 lg:columns-1 xl:columns-2">
          {/* What the book is about comes first, so nobody scrolls past other cards to find it. */}
          <Suspense fallback={<Card className="min-h-48 animate-pulse motion-reduce:animate-none" aria-busy="true" />}>
            <AboutCard
              bookId={book.id}
              series={
                series || collects ? (
                  <>
                    {series && <SeriesLine series={series} comic={comic} />}
                    {collects && <CollectsLine collects={collects} />}
                  </>
                ) : undefined
              }
            />
          </Suspense>

          {copyFirst && (
            <Suspense fallback={null}>
              <GetACopyCard bookId={book.id} as="card" stores={!comic} today={today} />
            </Suspense>
          )}

          <Suspense fallback={<Card className="min-h-36 animate-pulse motion-reduce:animate-none" aria-busy="true" />}>
            <PeopleSection
              bookId={book.id}
              title={book.title}
              clubReads={clubReads}
              nextMeeting={nextMeeting}
              meetingNote={meetingNote}
              timeZone={timeZone}
              reviews={reviews}
              finished={shelf?.status === "finished"}
              viewer={viewer}
              filterProfanity={filterProfanity}
            />
          </Suspense>

          {shelf && comic?.metron_series_id && comic.kind === "issue" && (
            <Section title="Catch up on the run">
              <CatchUpForm
                bookId={book.id}
                defaultThrough={series?.series_position != null && series.series_position > 1 ? Math.ceil(series.series_position) - 1 : null}
              />
              <p className="text-xs text-ink-faint">
                Comic details from{" "}
                <a href="https://metron.cloud" target="_blank" rel="noreferrer" className="underline">
                  Metron
                </a>
                .
              </p>
            </Section>
          )}

          <MoreList>
            <Suspense fallback={<MoreRowLoading icon={MORE_ICON.quotes} label="Quotes" />}>
              <QuotesRow
                book={{
                  id: book.id,
                  title: book.title,
                  authors: book.authors,
                  chapters: chapterData.chapters,
                  totalPages: shelf?.total_pages ?? book.page_count,
                  startPercent: shelf?.status === "reading" ? shelf.progress_percent : null,
                  coverUrl: book.cover_url,
                  // Clubs first by what they're reading now; a book only on a club's "up next" has no discussion yet worth posting to.
                  clubs: clubReads
                    .filter((cr) => cr.status !== "upcoming")
                    .sort((a, b) => Number(b.status === "current") - Number(a.status === "current"))
                    .map((cr) => ({ clubBookId: cr.id, clubId: cr.club.id, name: cr.club.name })),
                }}
                filterProfanity={filterProfanity}
              />
            </Suspense>

            {me && (
              <Suspense fallback={null}>
                <HighlightsRow book={{ id: book.id, title: book.title, authors: book.authors }} />
              </Suspense>
            )}

            {me && (
              <Suspense fallback={<MoreRowLoading icon={MORE_ICON.friends} label="Friends" />}>
                <FriendsCard bookId={book.id} viewerId={me.id} filterProfanity={filterProfanity} />
              </Suspense>
            )}

            {shelf && (
              <MoreRow id="shelves" icon={MORE_ICON.shelves} label="Shelves" value={onShelves.length > 0 ? onShelves.join(", ") : "Add to a shelf"}>
                {collections.length === 0 && (
                  <p className="text-sm text-ink-muted">Group books your way, like Favorites or Cozy fantasy. Friends see them on your profile.</p>
                )}
                {collections.length > 0 && (
                  <ul className="flex flex-wrap gap-2">
                    {collections.map((c) => {
                      const on = c.entryIds.includes(shelf.id);
                      return (
                        <li key={c.id}>
                          <SaveForm action={toggleShelfBookAction}>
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
                          </SaveForm>
                        </li>
                      );
                    })}
                  </ul>
                )}
                <NewShelfForm entryId={shelf.id} bookId={book.id} />
              </MoreRow>
            )}

            {shelf && (
              <Suspense fallback={<MoreRowLoading icon={MORE_ICON.lend} label="Lend this copy" />}>
                <LendRow bookId={book.id} copyId={shelf.id} isPrivate={isPrivate} libraryHidden={settings.shelf_visibility === "only_me"} today={today} timeZone={timeZone} />
              </Suspense>
            )}

            {copy && shelf && onTheWay && (
              <MoreRow id="finish" icon={MORE_ICON.finish} label="Finish by" value={finishGoal ? planDate(finishGoal.finishBy, today) : "Pick a day"}>
                <Suspense fallback={<div aria-busy="true" className="min-h-40" />}>
                  <FinishByRow shelfId={shelf.id} bookId={book.id} copy={copy} goal={finishGoal} today={today} />
                </Suspense>
              </MoreRow>
            )}

            {shelf && (
              <MoreRow id="tags" icon={MORE_ICON.tags} label="Tags" value={tagsLine(tagsHere)}>
                <TagsEditor entryId={shelf.id} bookId={book.id} tags={tagsHere} mine={myTags.all} />
              </MoreRow>
            )}

            {shelf && (
              <MoreRow id="chapters" icon={MORE_ICON.chapters} label="Chapters" value={chapters ? String(chapters) : "Add"}>
                <ChaptersPanel
                  bookId={book.id}
                  searchHint={[book.title, book.authors[0]].filter(Boolean).join(" ")}
                  lists={chapterData.lists}
                  textSource={chapterData.textSource}
                  audioSource={chapterData.audioSource}
                  audibleAsin={chapterData.audibleAsin}
                  totalPages={shelf.total_pages ?? book.page_count}
                />
              </MoreRow>
            )}

            {shelf && (
              <MoreControlRow
                icon={MORE_ICON.lock}
                label="Private"
                note={
                  isPrivate
                    ? "On. Only you see this book: friends, clubs, feeds and pictures don't. It still counts in your stats."
                    : "Off. Friends and clubmates who can see your library see this book."
                }
              >
                <SaveForm action={updateShelfAction}>
                  <input type="hidden" name="shelfId" value={shelf.id} />
                  <input type="hidden" name="bookId" value={book.id} />
                  <input type="hidden" name="private" value={isPrivate ? "off" : "on"} />
                  <Button type="submit" size="sm" variant="secondary" aria-pressed={isPrivate} className="shrink-0 whitespace-nowrap">
                    {isPrivate ? "Turn off" : "Turn on"}
                  </Button>
                </SaveForm>
              </MoreControlRow>
            )}

            {shelf && (
              <MoreControlRow
                icon={MORE_ICON.shield}
                label="Spoiler shield"
                note={shelf.spoiler_shield ? "On. Club discussion past your place stays hidden." : "Off. You see all club discussion, even what's ahead."}
              >
                <SaveForm action={updateShelfAction}>
                  <input type="hidden" name="shelfId" value={shelf.id} />
                  <input type="hidden" name="bookId" value={book.id} />
                  <input type="hidden" name="spoilerShield" value={shelf.spoiler_shield ? "off" : "on"} />
                  <Button type="submit" size="sm" variant="secondary" aria-pressed={shelf.spoiler_shield} className="shrink-0 whitespace-nowrap">
                    {shelf.spoiler_shield ? "Turn off" : "Turn on"}
                  </Button>
                </SaveForm>
              </MoreControlRow>
            )}

            {!copyFirst && (
              <Suspense fallback={comic ? null : <MoreRowLoading icon={MORE_ICON.copy} label="Get a copy" />}>
                <GetACopyCard bookId={book.id} as="row" stores={!comic} today={today} />
              </Suspense>
            )}

            {shelf && <ReadingLogRow events={events} bookId={book.id} timeZone={timeZone} summary={shelf.started_on ? `Started ${day(shelf.started_on, today)}` : null} />}
          </MoreList>
        </div>
      </div>

      {!comic && (
        <Suspense fallback={null}>
          <MoreLikeBook book={book} />
        </Suspense>
      )}
    </>
  );
}

/**
 * Bigger art for the same cover when it's already known (or found quickly); otherwise the
 * lookup finishes after the page is sent, so the next visit has it.
 */
/** The date form, once how much you read a day is known (it says whether the date fits). */
async function FinishByRow(props: Omit<ComponentProps<typeof FinishByForm>, "average" | "onDone">) {
  // A new date starts the form over, so its fields always show what is saved.
  return <FinishByForm key={`${props.goal?.finishBy}-${props.goal?.remind}`} {...props} average={await getMyDailyAverage()} />;
}

/** Whether the reader keeps their copy of this book private. */
async function privateCopy(bookId: string): Promise<boolean> {
  const viewer = await getViewer();
  if (!viewer) return false;
  const supabase = await createClient();
  return (await loadPrivateBookIds(supabase, viewer.id)).has(bookId);
}

function LockIcon() {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className="size-4 shrink-0" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <path d={MORE_ICON.lock} />
    </svg>
  );
}

async function sharperArt(coverUrl: string | null) {
  const id = coverIdFromUrl(coverUrl);
  if (id === null) return null;
  const lookup = largeCoverArt(id).catch(() => null);
  after(() => lookup.then(() => undefined));
  const art = await inTime(lookup, 300, null);
  return art && art.width > 400 ? { url: art.url, width: art.width } : null;
}

/** The cover; on a book of yours it opens "Choose cover art" (the pencil says so). */
async function Cover({ book, editable }: { book: BookRow; editable: boolean }) {
  const large = await sharperArt(book.cover_url);
  const cover = (
    // Where a cover tapped on the page before lands (components/cover-morph.tsx).
    <BookPageCover bookId={book.id}>
      <BookCover
        title={book.title}
        authors={book.authors}
        src={book.cover_url}
        large={large}
        sizes="(min-width: 640px) 128px, 112px"
        className="w-28 sm:w-32"
        priority
      />
    </BookPageCover>
  );
  if (!editable) return cover;
  return (
    <Link href={`/books/${book.id}/cover`} aria-label="Choose cover art" title="Choose cover art" className="group relative shrink-0">
      {cover}
      <span className="glass absolute -right-1.5 -bottom-1.5 grid size-7 place-items-center rounded-full bg-surface-raised text-ink-muted group-hover:text-ink">
        <svg aria-hidden viewBox="0 0 24 24" className="size-3.5" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
          <path d="M4 20h4L19 9l-4-4L4 16zM13.5 6.5l4 4" />
        </svg>
      </span>
    </Link>
  );
}

/**
 * Where you are with the book and the next thing to do: progress and the logger while you
 * read it, the date and your rating once you've finished. Every format logs the same way.
 */
function StateCard({
  shelf,
  book,
  comic,
  estimate,
  finish,
  finished,
  viewerId,
  today,
  lastEvent,
  audioSeconds,
  reviewOpen,
  timer,
  startsTimer,
  isPrivate,
  children,
}: {
  /** Whether the reading timer is timing this book, another one, or nothing. */
  timer: "this" | "other" | "none";
  /** Start the timer as the page opens (the app icon's shortcut). */
  startsTimer: boolean;
  shelf: ShelfEntry;
  book: BookRow;
  comic: BookComic | null;
  estimate: ReturnType<typeof estimateFinish> | null;
  finish: string | null;
  /** A finished book's heading and dates. */
  finished: ReturnType<typeof finishedLines> | null;
  viewerId: string | null;
  today: string;
  lastEvent: BookPageData["events"][number] | null;
  audioSeconds: number | null;
  reviewOpen: boolean;
  /** A private book stays off share pictures, so it offers none. */
  isPrivate: boolean;
  /** The logging form. */
  children: React.ReactNode;
}) {
  const status = shelf.status;
  const done = status === "finished" || status === "did_not_finish";
  const percent = wholePercent(shelf.progress_percent);
  const totalPages = shelf.total_pages ?? book.page_count;
  const totalSeconds = shelf.total_seconds ?? audioSeconds;
  const place =
    lastEvent?.page != null && totalPages
      ? `Page ${lastEvent.page} of ${totalPages}`
      : lastEvent?.position_seconds != null && totalSeconds
        ? `${formatDuration(lastEvent.position_seconds)} of ${formatDuration(totalSeconds)}`
        : shelf.format === "audiobook"
          ? "listened"
          : "read";
  const ids = (
    <>
      <input type="hidden" name="shelfId" value={shelf.id} />
      <input type="hidden" name="bookId" value={book.id} />
    </>
  );
  const statusMenu = <StatusMenu shelf={shelf} bookId={book.id} issue={comic?.kind === "issue"} />;
  const course = status === "reading" && comic?.kind !== "issue" ? courseLine(shelf.started_on, estimate?.finishDate ?? null, today) : null;
  const showReview = done || shelf.rating != null || !!shelf.review || reviewOpen;

  return (
    <Card id="log" className="flex scroll-mt-24 flex-col gap-4 p-card">
      {status === "reading" && (
        <div className="flex flex-col gap-2.5">
          <div className="flex items-start justify-between gap-3">
            <p className="flex flex-wrap items-baseline gap-x-2">
              <span className="font-display text-4xl leading-none font-semibold tracking-tight text-ink">{percent}%</span>
              <span className="text-sm whitespace-nowrap text-ink-muted">{place}</span>
            </p>
            {statusMenu}
          </div>
          <ProgressBar value={shelf.progress_percent} label={`${book.title} progress`} className="h-2" />
          {(course || estimate) && (
            <div className={cn(course && "flex items-start gap-2.5 pt-1")}>
              {course && <FlagIcon />}
              <div className="min-w-0">
                {course && <p className="text-[15px] leading-tight font-semibold text-ink">{course}</p>}
                {estimate && (
                  <p className="text-sm text-ink-muted">
                    {estimate.remaining}
                    {finish ? ` · ${finish}` : estimate.percentPerDay == null ? " · log a couple of times to see when you'll finish" : ""}
                  </p>
                )}
              </div>
            </div>
          )}
          <Suspense fallback={null}>
            <PaceNote bookId={book.id} viewerId={viewerId} />
          </Suspense>
        </div>
      )}

      {status === "want_to_read" && (
        <div className="flex items-start justify-between gap-3">
          <div className="flex flex-col gap-0.5">
            <p className="font-display text-xl font-semibold tracking-tight text-ink">On your list</p>
            <p className="text-sm text-ink-muted">{shelf.progress_percent > 0 ? describeProgress(shelf.format, shelf.progress_percent) : "Start it whenever you're ready."}</p>
          </div>
          {statusMenu}
        </div>
      )}

      {done && (
        <div className="flex items-start justify-between gap-3">
          <div className="flex min-w-0 items-start gap-3">
            <span
              aria-hidden
              className={cn("mt-0.5 grid size-9 shrink-0 place-items-center rounded-full", status === "finished" ? "bg-success-soft text-success" : "bg-surface-sunken text-ink-muted")}
            >
              <svg viewBox="0 0 24 24" className="size-5" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                <path d={status === "finished" ? "M5 12.5l4.5 4.5L19 7.5" : "M6 12h12"} />
              </svg>
            </span>
            <div className="flex min-w-0 flex-col gap-0.5">
              <p className="font-display text-xl leading-tight font-semibold tracking-tight text-ink">
                {finished ? finished.title : "Didn't finish"}
              </p>
              <p className="text-sm text-ink-muted">
                {finished ? (finished.detail ?? (comic?.kind === "issue" ? "Read" : "In your read books")) : percent > 0 ? `Stopped at ${percent}%` : "Set aside"}
              </p>
            </div>
          </div>
          {statusMenu}
        </div>
      )}

      {status === "finished" && !comic && (
        <Suspense fallback={null}>
          <MySpeed bookId={book.id} />
        </Suspense>
      )}

      {status === "finished" && !isPrivate && (
        <SharePictureButton
          request={{
            endpoint: "/api/v1/share-card",
            payload: { kind: "finished", bookId: book.id },
            linkPath: `/books/${book.id}`,
            fileName: shareCardFileName("finished", book.title),
            alt: `${book.title}, finished, on a picture to share`,
          }}
          note="The picture shows the book, your rating and how long it took. It doesn't name you."
        />
      )}

      {showReview && (
        <ReviewPanel
          key={`${shelf.rating}-${shelf.review ?? ""}-${shelf.moods.join()}-${shelf.pace ?? ""}`}
          shelfId={shelf.id}
          bookId={book.id}
          initial={shelf}
          finished={status === "finished"}
          startOpen={reviewOpen}
        />
      )}

      <LogPanel
        variant={status === "reading" ? "primary" : "secondary"}
        button={!done}
        actions={
          status === "reading" ? (
            <>
              {timer !== "this" && comic?.kind !== "issue" && <StartTimerButton shelfId={shelf.id} replacing={timer === "other"} auto={startsTimer} />}
              <SaveForm action={updateShelfAction} undo={undoShelfMoveAction}>
                {ids}
                <input type="hidden" name="status" value="finished" />
                <Button type="submit" variant="secondary">
                  {comic?.kind === "issue" ? "I read it" : "I finished it"}
                </Button>
              </SaveForm>
            </>
          ) : status === "want_to_read" ? (
            <SaveForm action={updateShelfAction} undo={undoShelfMoveAction} className="order-first">
              {ids}
              <input type="hidden" name="status" value="reading" />
              <Button type="submit">Start reading</Button>
            </SaveForm>
          ) : null
        }
      >
        {children}
      </LogPanel>
    </Card>
  );
}

/** While you read: how quickly the others got through it. */
async function PaceNote({ bookId, viewerId }: { bookId: string; viewerId: string | null }) {
  const note = paceNote(await getFinishTimes(bookId), viewerId);
  if (!note) return null;
  return (
    <a href="#finish-times" className="flex items-center gap-2.5 rounded-xl bg-accent-soft px-3 py-2 text-sm text-ink hover:text-accent">
      <Avatar name={note.who.display_name} src={note.who.avatar_url} size="sm" />
      {note.text}
    </a>
  );
}

/** Your pages an hour on a book you finished. Only ever your own. */
async function MySpeed({ bookId }: { bookId: string }) {
  return <BookSpeedLines speeds={await getMyReadingSpeeds(bookId)} />;
}

/** The status chip: move the book between Reading, Want to read, Finished and Did not finish. */
function StatusMenu({ shelf, bookId, issue }: { shelf: ShelfEntry; bookId: string; issue: boolean }) {
  const ids = (
    <>
      <input type="hidden" name="shelfId" value={shelf.id} />
      <input type="hidden" name="bookId" value={bookId} />
    </>
  );
  return (
    <Popover
      ariaLabel={`Status: ${STATUS_LABEL[shelf.status]}. Change`}
      buttonClassName={cn(chip, "shrink-0")}
      label={
        <>
          {STATUS_LABEL[shelf.status]}
          <Chevron />
        </>
      }
    >
      {(["reading", "want_to_read"] as const)
        .filter((s) => s !== shelf.status)
        .map((s) => (
          <SaveForm key={s} action={updateShelfAction} undo={undoShelfMoveAction}>
            {ids}
            <input type="hidden" name="status" value={s} />
            <PendingButton type="submit" className={menuItem}>
              {s === "reading" ? (shelf.status === "finished" ? "Reading it again" : "Reading now") : "Want to read"}
            </PendingButton>
          </SaveForm>
        ))}
      {shelf.status === "finished" ? (
        <FinishedEarlierForm shelfId={shelf.id} bookId={bookId} label="Change finish date" current={shelf.finished_on} />
      ) : (
        <>
          <SaveForm action={updateShelfAction} undo={undoShelfMoveAction}>
            {ids}
            <input type="hidden" name="status" value="finished" />
            <input type="hidden" name="finishedWhen" value="today" />
            <PendingButton type="submit" className={menuItem}>
              {issue ? "Read it today" : "Finished it today"}
            </PendingButton>
          </SaveForm>
          <FinishedEarlierForm shelfId={shelf.id} bookId={bookId} label={issue ? "Read it before…" : "Finished it before…"} current={null} />
        </>
      )}
      {shelf.status !== "did_not_finish" && (
        <SaveForm action={updateShelfAction} undo={undoShelfMoveAction}>
          {ids}
          <input type="hidden" name="status" value="did_not_finish" />
          <PendingButton type="submit" className={menuItem}>
            Did not finish
          </PendingButton>
        </SaveForm>
      )}
    </Popover>
  );
}

/** The ••• menu: the things you do to a book once in a while. */
function MoreMenu({ shelf, book }: { shelf: ShelfEntry; book: BookRow }) {
  const done = shelf.status === "finished" || shelf.status === "did_not_finish";
  return (
    <Popover
      ariaLabel="More for this book"
      closeOnSubmit={false}
      buttonClassName="glass grid size-8 place-items-center rounded-full text-ink hover:border-line-strong hover:bg-surface-sunken"
      label={
        <svg aria-hidden viewBox="0 0 24 24" className="size-5" fill="currentColor">
          <circle cx="5" cy="12" r="1.8" />
          <circle cx="12" cy="12" r="1.8" />
          <circle cx="19" cy="12" r="1.8" />
        </svg>
      }
    >
      <Link href={`/books/${book.id}/details`} className={menuItem}>
        Edit details
      </Link>
      {done && (
        <a href="#log" className={menuItem}>
          Log progress
        </a>
      )}
      {!done && shelf.rating == null && !shelf.review && (
        <Link href={`/books/${book.id}?rate=1#review`} className={menuItem}>
          Rate or review
        </Link>
      )}
      <details className="group rounded-lg">
        <summary className={cn(menuItem, "cursor-pointer list-none text-danger")}>Remove from library…</summary>
        <SaveForm action={removeFromShelfAction} className="flex flex-col gap-2 px-3 pt-1 pb-2">
          <input type="hidden" name="shelfId" value={shelf.id} />
          <p className="text-xs text-ink-muted">This takes it off your shelves and deletes your log, rating and review for it.</p>
          <Button type="submit" size="sm" variant="danger">
            Remove it
          </Button>
        </SaveForm>
      </details>
    </Popover>
  );
}

/**
 * "With your people", loaded after the page: which of your clubs are on this book (their
 * meeting, where everyone is, new discussion) and the friends and clubmates who have it.
 */
async function PeopleSection({
  bookId,
  title,
  clubReads,
  nextMeeting,
  meetingNote,
  timeZone,
  reviews,
  finished,
  viewer,
  filterProfanity,
}: {
  bookId: string;
  title: string;
  clubReads: BookPageData["clubReads"];
  nextMeeting: BookPageData["nextMeeting"];
  meetingNote: string | null;
  timeZone: string;
  reviews: BookPageData["reviews"];
  /** Buddies' reviews stay hidden until the viewer finishes too. */
  finished: boolean;
  viewer: RacePerson | null;
  filterProfanity: boolean;
}) {
  const current = clubReads.filter((cr) => cr.status === "current");
  const [people, times, cards, races, buddies, reviewCards] = await Promise.all([
    getBookPeople(bookId),
    getFinishTimes(bookId),
    // New comments and the meeting come with the club cards; without them the card still works.
    current.length > 0 ? getClubCards().catch(() => new Map() as Awaited<ReturnType<typeof getClubCards>>) : null,
    Promise.all(current.map((cr) => getClubRace(cr.id).catch(() => []))),
    buddiesHidingReviews(bookId, finished).catch(() => new Set<string>()),
    // The cheers and replies on what each of them made of it. Without them the reviews still show.
    getBookReviewCards(bookId).catch(() => []),
  ]);
  const meetingFmt = new Intl.DateTimeFormat("en-US", { timeZone, weekday: "short", month: "short", day: "numeric" });
  const order = ["current", "upcoming", "finished"];
  const clubs: ClubContext[] = clubReads
    .map((cr) => {
      const card = cards?.get(cr.club.id);
      const mine = card?.clubBookId === cr.id ? card : null;
      const meeting =
        nextMeeting?.club_id === cr.club.id
          ? { id: nextMeeting.id, label: meetingFmt.format(new Date(nextMeeting.starts_at)), note: meetingNote }
          : mine?.meeting
            ? { id: mine.meeting.id, label: meetingFmt.format(new Date(mine.meeting.startsAt)), note: null }
            : null;
      return {
        clubBookId: cr.id,
        clubId: cr.club.id,
        clubName: cr.club.name,
        status: cr.status,
        newComments: mine?.newComments ?? 0,
        meeting: cr.status === "finished" ? null : meeting,
        race: races[current.indexOf(cr)] ?? [],
      };
    })
    .sort((a, b) => order.indexOf(a.status) - order.indexOf(b.status));
  const shown = buddies.size > 0 ? reviews.filter((r) => !buddies.has(r.user_id)) : reviews;
  // A buddy's card waits with their review.
  const answerable = reviewCards.filter((c) => !c.waits && !buddies.has(c.user.id));
  return <PeopleCard bookId={bookId} title={title} clubs={clubs} people={people} times={times} finished={finished} reviews={shown} cards={answerable} viewer={viewer} filterProfanity={filterProfanity} />;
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
      <summary className={cn(menuItem, "cursor-pointer list-none")}>{label}</summary>
      <SaveForm action={updateShelfAction} undo={undoShelfMoveAction} className="mt-2 flex flex-col gap-2 px-3 pb-2">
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
      </SaveForm>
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
 * A trade's single issues: "Collects World War Hulk #1–5", and when the reader already read
 * some of them as issues, how many, so the same story isn't logged twice by accident.
 */
function CollectsLine({ collects }: { collects: CollectsProgress }) {
  const read = collectsReadLine(collects.read, collects.total);
  return (
    <p className="text-sm text-ink-muted">
      Collects {collects.label}
      {read && (
        <>
          <br />
          <span className="text-ink">{read}</span>
        </>
      )}
      {collects.gcdId && (
        // The list is CC BY-SA data from the Grand Comics Database: credit it, linked.
        <>
          <br />
          <span className="text-xs text-ink-faint">
            Issue list from the{" "}
            <a href={gcdIssueUrl(collects.gcdId)} target="_blank" rel="noreferrer" className="underline">
              Grand Comics Database
            </a>
          </span>
        </>
      )}
    </p>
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
