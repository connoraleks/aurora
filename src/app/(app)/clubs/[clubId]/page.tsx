import type { Metadata } from "next";
import { notFound } from "next/navigation";
import Link from "next/link";
import type { ReactNode } from "react";
import { BookCoverLink, BookTitleLink } from "@/components/book-links";
import { ClubCardShare } from "@/components/club-card-share";
import { ClubFinishBy } from "@/components/club-finish-by";
import { BookShelf, PortraitShelf, RoomHeading, RoomStats, type RoomMember } from "@/components/club-room";
import { RoomMembers, RoomRow, RoomTiles, RoomTrophies, type RoomTile } from "@/components/club-room-cards";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { HeaderPictureSlot } from "@/components/header-picture";
import { isPollOpen } from "@/components/poll-card";
import { ActionIcon, ProfileActionRow, profileActionClasses } from "@/components/profile-actions";
import { ThemeWash, themeClasses, themeStyle } from "@/components/profile-space";
import { RaceLine } from "@/components/race-line";
import { SharedBooks } from "@/components/shared-books";
import { StartClubBook } from "@/components/start-club-book";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardTitle } from "@/components/ui/card";
import { Forward } from "@/components/ui/menu-icons";
import { conversationPreview } from "@/domain/chat";
import { winnerRow } from "@/domain/club-books";
import {
  booksStatus,
  chatStatus,
  clubStanding,
  libraryStatus,
  meetingsStatus,
  pollsStatus,
  reportsStatus,
  voteStatus,
  wishlistStatus,
} from "@/domain/club-hub";
import { PAST_WORDS } from "@/domain/club-past-books";
import { ROOM_WORDS, clubTheme, memberBadge, memberLine, roomShelf, roomStats } from "@/domain/club-room";
import { formatMeetingTime } from "@/domain/meetings";
import type { RaceRow } from "@/domain/race";
import { dayKey } from "@/domain/stats";
import { possessive } from "@/domain/words";
import { getClubChat } from "@/lib/chat";
import { getClubGoal } from "@/lib/club-goals";
import { getClubLibraryLatest } from "@/lib/club-library";
import { getClubRoom, getRoomLook } from "@/lib/club-room";
import { getClubSuperlatives } from "@/lib/club-superlatives";
import { getClubQuests } from "@/lib/competition";
import {
  countOpenReports,
  getClub,
  getClubWishlists,
  getFinishedClubBooks,
  getLastPick,
  getMembersProgress,
  getMyProfile,
  getPolls,
  getOpenRound,
  getWishlistOverlap,
} from "@/lib/data";
import { getClubDiscussionUnread, markSeen } from "@/lib/notifications";
import { getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { RsvpButtons, rsvpCounts } from "./meetings/rsvp-buttons";
import { NewCount } from "./new-count";

export const metadata: Metadata = { title: "Club" };

/** The vote's winner while it waits in Up next, under the book being read. Admins start it here. */
function WaitingWinner({ book, row, votePath, children }: { book: Parameters<typeof BookCoverLink>[0]["book"]; row: { title: string; detail: string }; votePath: string; children: ReactNode }) {
  return (
    <div className="flex flex-wrap items-center gap-3 border-t border-line pt-4">
      <BookCoverLink book={book} className="w-11" />
      <Link href={votePath} className="flex min-w-0 flex-1 flex-col hover:text-accent">
        <span className="font-medium">{row.title}</span>
        <span className="text-sm text-ink-muted">{row.detail}</span>
      </Link>
      {children}
    </div>
  );
}

const upTo99 = (n: number) => (n > 99 ? "99+" : String(n));

/**
 * A club's page (Connor's pick, 2026-12-29; src/domain/club-room.ts). It opens with the club's
 * name over the book it is reading, everyone's place in it and what to do about it, then the
 * club's numbers and its next meeting. Six tiles open the rest, and the cards under them are what
 * the club is proud of: its room (the shelf with books it read together, seals and portraits,
 * Add past books, Decorate and Club card), books in common, members, trophies. The whole page is in the club's
 * own color, with its books glowing behind it. What you do for the club is on those pages (Invite on People, Choose a book on Books,
 * Schedule on Meetings); the gear is Club settings. The iPhone app's ClubView matches.
 */
export default async function ClubPage({ params }: PageProps<"/clubs/[clubId]">) {
  const { clubId } = await params;
  const seen = markSeen({ club: clubId });
  const club = await getClub(clubId);
  if (!club) notFound();
  const isAdmin = club.myRole !== "member";
  const current = club.currentBooks.find((cb) => cb.status === "current");
  const upNext = club.currentBooks.filter((cb) => cb.status === "upcoming");
  const memberIds = club.members.map((m) => m.user_id);
  const [viewer, progress, polls, openRound, overlaps, wishlists, room, roomLook, superlatives, openReports, quests, finished, unread, goal, chat, me, timeZone, library, pick] =
    await Promise.all([
      getViewer(),
      current ? getMembersProgress(current.book_id, memberIds) : Promise.resolve([]),
      getPolls(club.id, 5),
      getOpenRound(club.id),
      getWishlistOverlap(club.id),
      getClubWishlists(club.id),
      getViewerTimeZone().then((tz) => getClubRoom(club.id, tz)),
      getRoomLook(club.id),
      getClubSuperlatives(club.id),
      isAdmin ? countOpenReports(club.id) : Promise.resolve(0),
      getClubQuests(club.id),
      getFinishedClubBooks(club.id),
      getClubDiscussionUnread(club.id),
      getClubGoal(club.id),
      getClubChat(club.id),
      getMyProfile(),
      getViewerTimeZone(),
      getClubLibraryLatest(club.id),
      // What the last vote picked, while it waits to be started.
      upNext.length > 0 ? getLastPick(club.id) : null,
    ]);
  await seen;

  const viewerId = viewer?.id ?? null;
  const today = dayKey(new Date(), timeZone);
  const base = `/clubs/${club.id}`;
  const members: (RoomMember & Pick<(typeof club.members)[number], "role" | "joined_at">)[] = club.members.map((m) => ({
    id: m.user_id,
    username: m.profile?.username ?? null,
    name: m.profile?.display_name ?? "Member",
    avatar_url: m.profile?.avatar_url ?? null,
    role: m.role,
    joined_at: m.joined_at,
  }));
  const memberName = (id: string) => (id === viewerId ? "You" : (members.find((m) => m.id === id)?.name ?? "Member"));
  const myProgress = progress.find((p) => p.user_id === viewerId);
  // The line shows where everyone is, not how the week went (that's on the Books page).
  const race: RaceRow[] = progress
    .filter((p) => p.status !== "want_to_read" || p.progress_percent > 0)
    .map((p) => ({ user_id: p.user_id, percent: p.progress_percent, week_ago_percent: p.progress_percent, finished: p.status === "finished" }));
  const racers = new Map(members.flatMap((m) => (m.username ? [[m.id, { id: m.id, username: m.username, display_name: m.name, avatar_url: m.avatar_url }] as const] : [])));

  // New comments on a finished book light the line to the Books page; the current book's show on Discussion.
  const pastUnread = finished.reduce((n, cb) => n + (unread[cb.id] ?? 0), 0);
  const favorite = finished.find((cb) => cb.is_favorite)?.book.id ?? null;
  const shelf = roomShelf(current?.book ?? null, finished.map((cb) => ({ ...cb.book, clubBookId: cb.id })), favorite);
  const vote = voteStatus(openRound);
  const waiting = pick && upNext.find((cb) => cb.book_id === pick.bookId);
  const next = club.meetings[0];
  const booksTile: RoomTile = { href: `${base}/books`, title: "Books", icon: "books", status: booksStatus(upNext[0]?.book.title ?? null, finished.length) };

  const tiles: RoomTile[] = [
    // Gone when an admin switched it off, and the club's books take its place.
    chat
      ? {
          href: `/messages/${chat.id}`,
          title: "Chat",
          icon: "chat",
          status: chatStatus(chat.last ? conversationPreview(chat, viewerId ?? "", me?.filter_profanity ?? true, timeZone) : null),
          badge: chat.unread && !chat.muted ? { text: upTo99(chat.unread), label: `${upTo99(chat.unread)} new` } : null,
        }
      : booksTile,
    { href: `${base}/vote`, title: "Vote", icon: "vote", status: vote.line, badge: vote.yourTurn ? { text: "1", label: "Your turn" } : null },
    { href: `${base}/library`, title: "Library", icon: "library", status: libraryStatus(library.count) },
    { href: `${base}/meetings`, title: "Meetings", icon: "meetings", status: meetingsStatus(next) },
    { href: `${base}/wishlists`, title: "Wishlists", icon: "wishlists", status: wishlistStatus(overlaps.length, wishlists.length) },
    { href: `${base}/polls`, title: "Polls", icon: "polls", status: pollsStatus(polls.filter((p) => isPollOpen(p)).length) },
  ];

  const theme = clubTheme(club.look);
  const glow = [...(current ? [current] : []), ...finished].map((cb) => cb.book);
  return (
    <div
      {...(theme ? { "data-theme-root": true, style: themeStyle(theme) } : {})}
      className={`mx-auto flex max-w-5xl flex-col gap-6 ${theme ? themeClasses(theme) : ""}`}
    >
      {/* The club's books glow behind its page as yours do behind your profile: the one it's reading, and its shelf along the bottom. */}
      {glow[0] ? <CoverBackdrop book={glow[0]} shelf={glow.slice(1)} className="-z-[9]" wash={theme ? "page" : "app"} /> : theme && <ThemeWash className="-z-[9]" />}
      <RoomHeading name={club.name} look={club.look} settingsPath={`${base}/settings`} />
      {/* On a laptop there are two columns, each stacked by itself: the book, the numbers, the
          meeting and the club room beside the rest. The first reaches past the tiles' row and the
          last cards start in the second, so neither waits for the other. On a phone they follow
          each other as written. */}
      <div className="grid grid-cols-1 gap-4 sm:gap-6 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] lg:grid-rows-[auto_auto_1fr] lg:items-start">
        <div className="flex min-w-0 flex-col gap-4 sm:gap-6 lg:row-span-2">
          <section
            aria-label="This week's book"
            className="glass rounded-[28px] p-card"
            style={{ borderColor: "color-mix(in srgb, var(--accent) 45%, transparent)" }}
          >
            <h2 className="sr-only">This week&apos;s book</h2>
            <div className="flex flex-col gap-4">
              {current ? (
                <div className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-4 gap-y-3 sm:gap-x-5">
                  <div className="sm:row-span-2">
                    <BookCoverLink book={current.book} className="w-20 sm:w-28" />
                  </div>
                  <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-2 self-start">
                    <div className="flex min-w-0 flex-col">
                      <BookTitleLink book={current.book} className="text-2xl" />
                      {current.book.authors.length > 0 && <span className="text-sm text-ink-muted">{current.book.authors.join(", ")}</span>}
                    </div>
                    {(isAdmin || current.finish_by) && (
                      <ClubFinishBy
                        key={current.id}
                        clubId={club.id}
                        clubBookId={current.id}
                        title={current.book.title}
                        finishBy={current.finish_by}
                        today={today}
                        canEdit={isAdmin}
                        beside
                      />
                    )}
                  </div>
                  <div className="col-span-2 flex min-w-0 flex-col gap-3 sm:col-span-1 sm:col-start-2">
                    <RaceLine rows={race} people={racers} viewerId={viewerId} readingIds={new Set()} filled />
                    <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
                      {/* A full 44px line with a chevron, so it reads as something to tap. */}
                      <Link href={`${base}/books`} className="-my-2 inline-flex min-h-11 items-center gap-1 text-sm text-ink-muted hover:text-ink">
                        {clubStanding(progress, viewerId, memberName)}
                        {pastUnread > 0 && <NewCount n={pastUnread} />}
                        <Forward className="size-3.5" />
                      </Link>
                      <div className="flex flex-wrap gap-2">
                        <ButtonLink href={`${base}/books/${current.id}`} size="sm">
                          Discussion
                          {unread[current.id] ? <NewCount n={unread[current.id]} onButton /> : null}
                        </ButtonLink>
                        <ButtonLink href={`/books/${current.book.id}#log`} size="sm" variant="secondary">
                          {myProgress ? "Log progress" : "Start reading"}
                        </ButtonLink>
                      </div>
                    </div>
                  </div>
                </div>
              ) : (
                <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
                  <div className="flex min-w-0 flex-col">
                    <p className="font-display text-xl font-semibold tracking-tight text-ink">No book picked yet</p>
                    <p className="text-sm text-ink-muted">{isAdmin ? "Choose the club's next read, or put a few up next." : "An admin will pick the next read."}</p>
                    <Link href={`${base}/books`} className="inline-flex min-h-11 items-center gap-1 self-start text-sm text-ink-muted hover:text-ink">
                      {booksStatus(upNext[0]?.book.title ?? null, finished.length)}
                      {pastUnread > 0 && <NewCount n={pastUnread} />}
                      <Forward className="size-3.5" />
                    </Link>
                  </div>
                  {isAdmin && (
                    <ButtonLink href={`/books/add?club=${club.id}`} size="sm">
                      Choose a book
                    </ButtonLink>
                  )}
                </div>
              )}

              {waiting && (
                <WaitingWinner
                  book={waiting.book}
                  row={winnerRow({ title: waiting.book.title, nominations: pick.nominations, isAdmin, current: current?.book.title ?? null })}
                  votePath={`${base}/vote`}
                >
                  {isAdmin && (
                    <StartClubBook
                      look="row"
                      clubId={club.id}
                      clubBookId={waiting.id}
                      title={waiting.book.title}
                      finishBy={waiting.finish_by}
                      current={current?.book.title ?? null}
                      today={today}
                    />
                  )}
                </WaitingWinner>
              )}
            </div>
          </section>

          {room && <RoomStats stats={roomStats(room, today, timeZone, finished.length)} />}

          {next && (
            <Card>
              <CardBody className="flex flex-col gap-3">
                <Link href={`${base}/meetings/${next.id}`} className="flex flex-col gap-0.5 hover:text-accent">
                  <span className="text-xs font-semibold text-ink-muted">Next meeting</span>
                  <span className="font-medium">{formatMeetingTime(next.starts_at, next.timezone, { withZone: true })}</span>
                  <span className="text-sm text-ink-muted">
                    {next.title}
                    {next.location ? ` · ${next.location}` : ""}
                  </span>
                  <span className="text-xs text-ink-faint">{rsvpCounts(next.rsvps)}</span>
                </Link>
                <RsvpButtons clubId={club.id} meetingId={next.id} mine={next.rsvps.find((r) => r.user_id === viewerId)?.response ?? null} />
              </CardBody>
            </Card>
          )}
        </div>

        <div className="flex min-w-0 flex-col gap-4 sm:gap-6 lg:col-start-2 lg:row-start-1">
          {/* Reports wait for an admin, so they come first; settled ones stay in Club settings. */}
          {openReports > 0 && (
            <Card className="overflow-hidden">
              <RoomRow href={`${base}/reports`} title="Reports" status={reportsStatus(openReports)} badge={String(openReports)} />
            </Card>
          )}
          <RoomTiles tiles={tiles} />
        </div>

        <section aria-label={`${possessive(club.name)} room`} className="glass relative min-w-0 overflow-hidden rounded-2xl p-card lg:col-start-1 lg:row-start-3">
          <div className="flex flex-col gap-4">
            <CardTitle>{ROOM_WORDS.room}</CardTitle>
            <div className="flex flex-col gap-3">
              <BookShelf look={roomLook} last={shelf.last} others={shelf.others} favorite={favorite} />
              {shelf.last ? (
                <Link href={`${base}/books/${shelf.last.clubBookId}`} className="-my-2 inline-flex min-h-11 items-center self-start text-sm text-ink-muted hover:text-ink">
                  <span>
                    {ROOM_WORDS.finished} <span className="font-semibold text-ink">{shelf.last.title}</span>
                  </span>
                </Link>
              ) : (
                <p className="text-sm text-ink-muted">{ROOM_WORDS.firstBook}</p>
              )}
            </div>
            <PortraitShelf look={roomLook} seals={quests.filter((q) => q.completed_at)} members={members} peoplePath={`${base}/people`} />
            {club.description && <p className="text-sm text-ink-muted">{club.description}</p>}
            <ProfileActionRow>
              {isAdmin && (
                <Link href={`${base}/books/past`} className={profileActionClasses({ iconAbove: true })}>
                  <ActionIcon>
                    <path d="M5 4.5v15M9 4.5v15M13.2 5.2l1.4 6" />
                    <path d="M17.5 13.5v7M14 17h7" />
                  </ActionIcon>
                  {PAST_WORDS.title}
                </Link>
              )}
              {isAdmin && (
                <Link href={`${base}/settings#room`} className={profileActionClasses({ iconAbove: true })}>
                  <ActionIcon>
                    <path d="M9.8 12 18.4 3.7a1.35 1.35 0 0 1 1.9 1.9L12 14.2" />
                    <path d="M9.8 12c-2.7-.3-4.4 1.2-4.6 3.5-.1 1.7-.8 2.8-2.2 3.6 3.7 1.5 8.8.8 9-4.9z" />
                  </ActionIcon>
                  {ROOM_WORDS.decorate}
                </Link>
              )}
              <ClubCardShare clubId={club.id} clubName={club.name} timeZone={timeZone} canInvite={isAdmin} className={profileActionClasses({ iconAbove: isAdmin })}>
                <ActionIcon>
                  <rect x="3" y="5" width="18" height="14" rx="2.5" />
                  <path d="M6.5 15.5v-7M9.3 15.5v-7M12.1 15.5v-7M15 8.8l2.5 6.7" />
                </ActionIcon>
                {ROOM_WORDS.card}
              </ClubCardShare>
            </ProfileActionRow>
          </div>
          <HeaderPictureSlot underActions />
        </section>

        <div className="flex min-w-0 flex-col gap-4 sm:gap-6 lg:col-start-2 lg:row-span-2 lg:row-start-2">
          {room && (
            <SharedBooks
              books={room.shared}
              total={room.sharedCount}
              members={members.length}
              readers={Object.fromEntries(members.map((m) => [m.id, { name: m.name, isYou: m.id === viewerId, avatar_url: m.avatar_url }]))}
            />
          )}
          <RoomMembers
            members={members.map((m) => {
              const place = progress.find((p) => p.user_id === m.id);
              return {
                ...m,
                line: memberLine({
                  current: current?.book ?? null,
                  place: place ? { percent: place.progress_percent, finished: place.status === "finished" } : null,
                  reading: room?.members.get(m.id) ?? null,
                  joinedAt: m.joined_at,
                }),
                badge: memberBadge({ user_id: m.id, role: m.role }, room?.founder ?? null, superlatives),
              };
            })}
            peoplePath={`${base}/people`}
            canInvite={isAdmin}
          />
          <RoomTrophies quests={quests} goal={goal} clubId={club.id} />
        </div>
      </div>
    </div>
  );
}
