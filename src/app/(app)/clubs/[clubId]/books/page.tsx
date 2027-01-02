import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Chevron } from "@/components/ui/menu-icons";
import { BookCoverLink, BookTitleLink } from "@/components/book-links";
import { ClubBookDetails, ClubBookWhen } from "@/components/club-book-details";
import { ClubShareHeader } from "@/components/club-share";
import { ClubFinishBy } from "@/components/club-finish-by";
import { ClubFinishShare } from "@/components/club-finish-share";
import { ClubQuestBars } from "@/components/league";
import { PersonLink } from "@/components/person-link";
import { RaceLine, type RacePerson } from "@/components/race-line";
import { SharePictureButton } from "@/components/share-picture";
import { StartClubBook } from "@/components/start-club-book";
import { ButtonLink, buttonClasses } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { Popover } from "@/components/ui/popover";
import { ProgressBar } from "@/components/ui/progress";
import { menuItem } from "@/components/ui/menu";
import { describeInMyFormat } from "@/domain/chapters";
import { PAST_WORDS } from "@/domain/club-past-books";
import { sharesOn } from "@/domain/club-showing";
import { readingSince } from "@/domain/club-hub";
import { describeProgress } from "@/domain/progress";
import { shareCardFileName } from "@/domain/share-card-files";
import { dayKey } from "@/domain/stats";
import { counted } from "@/domain/words";
import { getClubShowing } from "@/lib/club-showing";
import { getClubQuests } from "@/lib/competition";
import {
  getBookChapters,
  getClub,
  getClubRace,
  getFinishedClubBooks,
  getMembersProgress,
  getReadingNow,
} from "@/lib/data";
import { getClubDiscussionUnread } from "@/lib/notifications";
import { getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { setClubBookStatusAction } from "../../actions";
import { NewCount } from "../new-count";
import { MarkFinished } from "./mark-finished";
import { AskFirstButton } from "@/components/ui/ask-first";

export const metadata: Metadata = { title: "Club books" };

/**
 * A club's books, one tap from the club page's "Books" row: the book it is reading now with
 * where everyone is, what is up next, and every finished book with its discussion.
 */
export default async function ClubBooksPage({ params }: PageProps<"/clubs/[clubId]/books">) {
  const { clubId } = await params;
  const club = await getClub(clubId);
  if (!club) notFound();
  const isAdmin = club.myRole !== "member";
  const current = club.currentBooks.find((cb) => cb.status === "current");
  const upNext = club.currentBooks.filter((cb) => cb.status === "upcoming");
  const memberIds = club.members.map((m) => m.user_id);
  const [viewer, progress, chapterData, race, readingNow, quests, finished, unread, timeZone, showing] = await Promise.all([
    getViewer(),
    current ? getMembersProgress(current.book_id, memberIds) : Promise.resolve([]),
    current ? getBookChapters(current.book_id) : Promise.resolve(null),
    current ? getClubRace(current.id) : Promise.resolve([]),
    getReadingNow(memberIds),
    getClubQuests(club.id),
    getFinishedClubBooks(club.id),
    getClubDiscussionUnread(club.id),
    getViewerTimeZone(),
    upNext.length > 0 ? getClubShowing(club.id) : Promise.resolve(null),
  ]);
  // While a round is open its own page shares it, and a link would show the round, not these.
  const shares = sharesOn("up_next", showing);
  const today = dayKey(new Date(), timeZone);
  const since = readingSince(current?.started_at ?? null, today, timeZone);
  const myProgress = progress.find((p) => p.user_id === viewer?.id);
  const chapters = chapterData?.chapters ?? [];
  // Where others are, in the viewer's own format ("Ch. 12 · about p. 210 in yours").
  const inMyFormat = (percent: number) =>
    myProgress
      ? describeInMyFormat(percent, {
          chapters,
          viewerPercent:
            myProgress.status === "finished" || !myProgress.spoiler_shield ? 100 : myProgress.progress_percent,
          viewerFormat: myProgress.format,
          viewerPages: myProgress.total_pages,
          viewerSeconds: myProgress.total_seconds,
        })
      : null;
  const people = new Map<string, RacePerson>(
    club.members
      .filter((m) => m.profile)
      .map((m) => [
        m.user_id,
        {
          id: m.user_id,
          username: m.profile!.username,
          display_name: m.profile!.display_name,
          avatar_url: m.profile!.avatar_url,
        },
      ]),
  );
  const readingIds = new Set(readingNow.map((r) => r.user.id));
  const memberName = (id: string) => club.members.find((m) => m.user_id === id)?.profile?.display_name ?? "Member";
  // Finished books with unread comments first, then the most recent.
  const pastBooks = [...finished].sort((a, b) => Number(Boolean(unread[b.id])) - Number(Boolean(unread[a.id])));

  return (
    <>
      <PageHeader back={{ href: `/clubs/${club.id}`, label: club.name }} title="Books" />
      <div className="flex flex-col gap-8">
        <Card>
          <CardHeader>
            <CardTitle>{current ? "Reading now" : "Pick a book"}</CardTitle>
            {isAdmin &&
              (current ? (
                // Mid-book, picking another is rare and replacing finishes the current one:
                // keep it, quieter, with the two choices spelled out.
                <Popover
                  ariaLabel="Choose a book: add one up next, or replace the current book"
                  buttonClassName={buttonClasses({ variant: "ghost", size: "sm", edge: "end" })}
                  label={
                    <>
                      Choose a book
                      <Chevron />
                    </>
                  }
                >
                  <Link href={`/books/add?club=${club.id}&as=upcoming`} className={menuItem}>
                    Add to Up next
                  </Link>
                  <Link href={`/books/add?club=${club.id}&as=current`} className={menuItem}>
                    Replace {current.book.title}…
                  </Link>
                </Popover>
              ) : (
                <ButtonLink href={`/books/add?club=${club.id}`} variant="secondary" size="sm">
                  Choose a book
                </ButtonLink>
              ))}
          </CardHeader>
          <CardBody className="flex flex-col gap-6">
            {!current ? (
              <EmptyState title="No book picked yet">
                {isAdmin ? "Choose the club's next read, or put a few up next." : "An admin will pick the next read."}
              </EmptyState>
            ) : (
              <div className="flex flex-col gap-5">
                <div className="flex items-start gap-4">
                  <BookCoverLink book={current.book} className="w-20" />
                  <div className="flex min-w-0 flex-col gap-1">
                    <BookTitleLink book={current.book} className="text-xl" />
                    <span className="text-sm text-ink-muted">{current.book.authors.join(", ")}</span>
                    {since && <span className="text-xs text-ink-muted">{since}</span>}
                    <div className="mt-2 flex flex-wrap gap-2">
                      <ButtonLink href={`/clubs/${club.id}/books/${current.id}`} size="sm">
                        Discussion
                        {unread[current.id] ? <NewCount n={unread[current.id]} /> : null}
                      </ButtonLink>
                      <ButtonLink href={`/books/${current.book.id}#log`} size="sm" variant="secondary">
                        {myProgress ? "Log progress" : "Start reading"}
                      </ButtonLink>
                      {isAdmin && (
                        <MarkFinished clubId={club.id} clubBookId={current.id} title={current.book.title} />
                      )}
                    </div>
                  </div>
                </div>

                <ClubFinishBy
                  key={current.id}
                  clubId={club.id}
                  clubBookId={current.id}
                  title={current.book.title}
                  finishBy={current.finish_by}
                  today={today}
                  canEdit={isAdmin}
                />

                <SharePictureButton
                  label="Share as picture"
                  variant="secondary"
                  request={{
                    endpoint: "/api/v1/share-card",
                    payload: { kind: "club_pick", clubBookId: current.id },
                    linkPath: `/books/${current.book.id}`,
                    fileName: shareCardFileName("club_pick", club.name),
                    alt: `${club.name} is reading ${current.book.title}, on a picture to share`,
                  }}
                  note="Shows the club's name, the book, the finish-by date and the next meeting's time, never its place."
                />

                <div className="flex flex-col gap-3">
                  <h3 className="text-sm font-semibold text-ink-muted">Where everyone is</h3>
                  <RaceLine rows={race} people={people} viewerId={viewer?.id ?? null} readingIds={readingIds} />
                  {progress.length === 0 ? (
                    <p className="text-sm text-ink-muted">Nobody has logged progress yet.</p>
                  ) : (
                    <ul className="flex flex-col gap-3">
                      {[...progress]
                        .sort((a, b) => b.progress_percent - a.progress_percent)
                        .map((p) => (
                          <li key={p.user_id} className="grid grid-cols-[8rem_1fr_auto] items-center gap-3 text-sm">
                            <PersonLink username={people.get(p.user_id)?.username} className="tap-target truncate">
                              {memberName(p.user_id)}
                            </PersonLink>
                            <ProgressBar value={p.progress_percent} label={`${memberName(p.user_id)}'s progress`} />
                            <span className="flex flex-col items-end text-right text-xs text-ink-faint">
                              <span>{describeProgress(p.format, p.progress_percent)}</span>
                              {p.user_id !== viewer?.id && inMyFormat(p.progress_percent) && (
                                <span>{inMyFormat(p.progress_percent)}</span>
                              )}
                            </span>
                          </li>
                        ))}
                    </ul>
                  )}
                </div>
              </div>
            )}
            <ClubQuestBars quests={quests} />
          </CardBody>
        </Card>

        <Card>
          {showing && shares ? (
            <ClubShareHeader
              clubId={club.id}
              clubName={club.name}
              showing={showing}
              aside={
                isAdmin && (
                  <ButtonLink href={`/books/add?club=${club.id}&as=upcoming`} variant="ghost" size="sm">
                    Add a book
                  </ButtonLink>
                )
              }
            >
              <CardTitle>Up next</CardTitle>
            </ClubShareHeader>
          ) : (
            <CardHeader>
              <CardTitle>Up next</CardTitle>
              {isAdmin && (
                <ButtonLink href={`/books/add?club=${club.id}&as=upcoming`} variant="ghost" edge="end" size="sm">
                  Add a book
                </ButtonLink>
              )}
            </CardHeader>
          )}
          <CardBody className="flex flex-col gap-3">
            {upNext.length === 0 ? (
              <p className="text-sm text-ink-muted">
                {isAdmin
                  ? "Nothing lined up. Add a book, or let the club vote on one."
                  : "Nothing lined up yet. The club's vote picks what's next."}
              </p>
            ) : (
              <>
                <ul className="flex flex-col gap-3">
                  {upNext.map((cb) => (
                    <li key={cb.id} className="flex flex-wrap items-center gap-3">
                      <BookCoverLink book={cb.book} className="w-10" />
                      <Link href={`/books/${cb.book.id}`} className="flex min-w-0 flex-1 flex-col hover:text-accent">
                        <span className="truncate font-medium">{cb.book.title}</span>
                        <span className="truncate text-sm text-ink-muted">{cb.book.authors.join(", ")}</span>
                      </Link>
                      {isAdmin && (
                        // "Start …?" and "Remove …?" take the line under the book while they ask.
                        <span className="flex flex-wrap gap-1 has-[[role=alertdialog]]:basis-full">
                          <StartClubBook
                            look="quiet"
                            clubId={club.id}
                            clubBookId={cb.id}
                            title={cb.book.title}
                            finishBy={cb.finish_by}
                            current={current?.book.title ?? null}
                            today={today}
                          />
                          <AskFirstButton
                            label="Remove"
                            edge="end"
                            ariaLabel={`Remove ${cb.book.title} from Up next`}
                            question={`Remove ${cb.book.title} from Up next?`}
                            confirmLabel="Remove"
                            danger
                            action={setClubBookStatusAction}
                            fields={{ clubId: club.id, clubBookId: cb.id, status: "remove" }}
                          />
                        </span>
                      )}
                    </li>
                  ))}
                </ul>
                {/* Everyone else can still share the next book by itself. */}
                {!shares && (
                  <SharePictureButton
                    label={upNext.length > 1 ? `Share ${upNext[0].book.title} as our next pick` : "Share our next pick"}
                    variant="ghost"
                    request={{
                      endpoint: "/api/v1/share-card",
                      payload: { kind: "club_pick", clubBookId: upNext[0].id },
                      linkPath: `/books/${upNext[0].book.id}`,
                      fileName: shareCardFileName("club_pick", club.name),
                      alt: `${club.name}'s next pick, ${upNext[0].book.title}, on a picture to share`,
                    }}
                  />
                )}
              </>
            )}
          </CardBody>
        </Card>

        {(pastBooks.length > 0 || isAdmin) && (
          <Card id="finished" className="scroll-mt-24">
            <CardHeader>
              <span className="flex items-baseline gap-2.5">
                <CardTitle>Finished</CardTitle>
                {pastBooks.length > 0 && <span className="text-xs text-ink-faint">{counted(pastBooks.length, "book")}</span>}
              </span>
              {isAdmin && (
                <ButtonLink href={`/clubs/${club.id}/books/past`} variant="ghost" edge="end" size="sm">
                  {PAST_WORDS.title}
                </ButtonLink>
              )}
            </CardHeader>
            <CardBody>
              {pastBooks.length === 0 && <p className="text-sm text-ink-muted">{PAST_WORDS.none}</p>}
              <ul className="flex flex-col gap-3">
                {pastBooks.map((cb) => (
                  <li key={cb.id} className="flex items-center gap-3">
                    <BookCoverLink book={cb.book} className="w-10" />
                    <Link href={`/books/${cb.book.id}`} className="flex min-w-0 flex-1 flex-col hover:text-accent">
                      <span className="truncate font-medium">{cb.book.title}</span>
                      <span className="truncate text-sm text-ink-muted">{cb.book.authors.join(", ")}</span>
                      <ClubBookWhen year={cb.read_year} month={cb.read_month} favorite={cb.is_favorite} />
                    </Link>
                    <ButtonLink
                      href={`/clubs/${club.id}/books/${cb.id}`}
                      size="sm"
                      variant={unread[cb.id] ? "secondary" : "ghost"}
                      edge={unread[cb.id] || isAdmin ? undefined : "end"}
                    >
                      Discussion
                      {unread[cb.id] ? <NewCount n={unread[cb.id]} /> : null}
                    </ButtonLink>
                    {isAdmin && (
                      <ClubBookDetails
                        clubId={club.id}
                        book={{ clubBookId: cb.id, title: cb.book.title, year: cb.read_year, month: cb.read_month, favorite: cb.is_favorite }}
                        today={today}
                      />
                    )}
                  </li>
                ))}
              </ul>
              {finished[0] && (
                <div className="mt-5">
                  <ClubFinishShare clubBookId={finished[0].id} clubName={club.name} bookId={finished[0].book.id} title={finished[0].book.title} />
                </div>
              )}
            </CardBody>
          </Card>
        )}
      </div>
    </>
  );
}
