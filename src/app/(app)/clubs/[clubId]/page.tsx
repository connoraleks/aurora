import type { Metadata } from "next";
import { notFound } from "next/navigation";
import Link from "next/link";
import { AuthorLinks } from "@/components/author-links";
import { BookCoverLink, BookTitleLink } from "@/components/book-links";
import { Card, CardBody } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import { GearIcon } from "@/components/settings-link";
import { ButtonLink } from "@/components/ui/button";
import { formatMeetingTime } from "@/domain/meetings";
import { isPollOpen } from "@/components/poll-card";
import { ClubFinishBy } from "@/components/club-finish-by";
import { ClubSeals } from "@/components/league";
import { getClubQuests } from "@/lib/competition";
import { clubGoalPath, clubGoalProgress } from "@/domain/club-goals";
import { conversationPreview } from "@/domain/chat";
import {
  booksStatus,
  chatStatus,
  clubStanding,
  meetingsStatus,
  noMeetingLine,
  peopleStatus,
  pollsStatus,
  readingSince,
  reportsStatus,
  libraryStatus,
  voteStatus,
  wishlistStatus,
} from "@/domain/club-hub";
import { dayKey } from "@/domain/stats";
import { getClubChat } from "@/lib/chat";
import { getClubGoal } from "@/lib/club-goals";
import { getClubLibraryLatest } from "@/lib/club-library";
import {
  countOpenReports,
  getClub,
  getClubLeaderboard,
  getClubWishlists,
  getFinishedClubBooks,
  getMembersProgress,
  getMyProfile,
  getPolls,
  getRounds,
  getWishlistOverlap,
} from "@/lib/data";
import { getViewerTimeZone } from "@/lib/time-zone";
import { getClubDiscussionUnread, markSeen } from "@/lib/notifications";
import { getViewer } from "@/lib/supabase/server";
import { RsvpButtons, rsvpCounts } from "./meetings/rsvp-buttons";
import { NewCount } from "./new-count";

export const metadata: Metadata = { title: "Club" };

/**
 * A club's page as a hub (Connor's pick, 2026-12-19, replacing four numbered sections): the
 * first card answers "this week" (the book with Discussion and Log, the day to finish it by,
 * the next meeting with RSVP), and one list under it opens everything else, each row with a short status. The things
 * you do for the club are on those pages (Invite on People, Choose a book on Books, Schedule on
 * Meetings, Start a poll on Polls); the gear by the name is Club settings. The iPhone app's
 * ClubView matches.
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
  const [viewer, progress, polls, rounds, overlaps, wishlists, board, openReports, quests, finished, unread, goal, chat, me, timeZone, library] =
    await Promise.all([
      getViewer(),
      current ? getMembersProgress(current.book_id, memberIds) : Promise.resolve([]),
      getPolls(club.id, 5),
      getRounds(club.id),
      getWishlistOverlap(club.id),
      getClubWishlists(club.id),
      getViewerTimeZone().then((tz) => getClubLeaderboard(club.id, tz)),
      isAdmin ? countOpenReports(club.id) : Promise.resolve(0),
      getClubQuests(club.id),
      getFinishedClubBooks(club.id),
      getClubDiscussionUnread(club.id),
      getClubGoal(club.id),
      getClubChat(club.id),
      getMyProfile(),
      getViewerTimeZone(),
      getClubLibraryLatest(club.id),
    ]);
  const viewerId = viewer?.id ?? null;
  const today = dayKey(new Date(), timeZone);
  const since = readingSince(current?.started_at ?? null, today, timeZone);
  const memberName = (id: string) =>
    id === viewerId ? "You" : (club.members.find((m) => m.user_id === id)?.profile?.display_name ?? "Member");
  // Someone who left the club since: the row names the book without them.
  const addedBy = (id: string | null) => (id && club.members.some((m) => m.user_id === id) ? memberName(id) : null);
  const myProgress = progress.find((p) => p.user_id === viewerId);
  const openRound = rounds.find((r) => r.status !== "closed");
  const vote = voteStatus(openRound, wishlists.length);
  const openPolls = polls.filter((p) => isPollOpen(p)).length;
  const next = club.meetings[0];
  // New comments on a finished book light the Books row; the current book's show on Discussion.
  const pastUnread = finished.reduce((n, cb) => n + (unread[cb.id] ?? 0), 0);
  const showGoal = goal && (goal.target || goal.can_edit);

  const rows: HubRow[] = [
    // First, under the book: talk is the everyday thing here. Gone when an admin switched it off.
    ...(chat
      ? [
          {
            href: `/messages/${chat.id}`,
            title: "Chat",
            status: chatStatus(chat.last ? conversationPreview(chat, viewerId ?? "", me?.filter_profanity ?? true, timeZone) : null),
            badge: chat.unread && !chat.muted ? `${chat.unread > 99 ? "99+" : chat.unread} new` : null,
          },
        ]
      : []),
    {
      href: `/clubs/${club.id}/library`,
      title: "Club library",
      status: libraryStatus(library.count, library.latest && { title: library.latest.title, by: addedBy(library.latest.addedBy) }),
    },
    { href: `/clubs/${club.id}/vote`, title: "Next book vote", status: vote.line, badge: vote.badge },
    { href: `/clubs/${club.id}/polls`, title: "Polls", status: pollsStatus(openPolls) },
    {
      href: `/clubs/${club.id}/wishlists`,
      title: "Wishlists",
      status: wishlistStatus(overlaps.length, overlaps[0]?.title ?? null, wishlists.length),
    },
    { href: `/clubs/${club.id}/meetings`, title: "Meetings", status: meetingsStatus(club.meetings.length) },
    {
      href: `/clubs/${club.id}/books`,
      title: "Books",
      status: booksStatus(upNext[0]?.book.title ?? null, finished.length),
      badge: pastUnread ? `${pastUnread > 99 ? "99+" : pastUnread} new` : null,
    },
    {
      href: `/clubs/${club.id}/people`,
      title: "People",
      status: peopleStatus(club.members.length, board, viewerId, memberName),
    },
  ];
  if (showGoal) {
    rows.push({
      href: clubGoalPath(club.id),
      title: "Club goal",
      status:
        goal.kind && goal.target
          ? clubGoalProgress({ kind: goal.kind, target: goal.target, progress: goal.progress })
          : `Set a ${goal.year} goal`,
    });
  }

  // Reports wait for an admin, so they come first; settled ones stay in Club settings.
  if (openReports > 0) {
    rows.unshift({ href: `/clubs/${club.id}/reports`, title: "Reports", status: reportsStatus(openReports), badge: String(openReports) });
  }

  await seen;
  return (
    <>
      {/* The gear sits by the name's top-right corner at every width (PageHeader would put
          its actions under the words on a phone, a screen away from where you look first). */}
      <div className="relative max-sm:[&_h1]:pr-11">
        <PageHeader
          eyebrow={
            <>
              Club ·{" "}
              <Link href={`/clubs/${club.id}/people`} className="tap-target underline decoration-line-strong underline-offset-4 hover:text-ink">
                {club.members.length} {club.members.length === 1 ? "member" : "members"}
              </Link>
            </>
          }
          lead={club.look.emblem ? <ClubEmblem look={club.look} clubName={club.name} size={72} /> : undefined}
          title={club.name}
          description={
            club.look.motto ? (
              <>
                <ClubMotto look={club.look} className="mb-2" />
                {club.description}
              </>
            ) : (
              club.description
            )
          }
        />
        <Link
          href={`/clubs/${club.id}/settings`}
          aria-label="Club settings"
          title="Club settings"
          className="tap-target absolute top-0 right-0 grid size-9 place-items-center rounded-full border border-line bg-surface text-ink-muted hover:border-line-strong hover:text-ink"
        >
          <GearIcon size={18} />
        </Link>
      </div>
      {quests.some((q) => q.completed_at) && (
        <div className="pb-8">
          <ClubSeals quests={quests} />
        </div>
      )}

      {/* On a laptop "this week" sits beside the list; on a phone the list follows it. */}
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] lg:items-start">
        <Card>
          <CardBody className="flex flex-col gap-5">
            <h2 className="sr-only">This week</h2>
            {current ? (
              <div className="flex items-start gap-4">
                <BookCoverLink book={current.book} className="w-16 sm:w-20" />
                <div className="flex min-w-0 flex-col gap-1">
                  <BookTitleLink book={current.book} className="text-xl" />
                  <span className="text-sm text-ink-muted">
                    <AuthorLinks authors={current.book.authors} />
                  </span>
                  {since && <span className="text-xs text-ink-muted">{since}</span>}
                  {/* A full 44px line with a chevron, so it reads as something to tap. */}
                  <Link
                    href={`/clubs/${club.id}/books`}
                    className="inline-flex min-h-11 items-center gap-1 self-start text-xs text-ink-muted hover:text-ink"
                  >
                    {clubStanding(progress, viewerId, memberName)}
                    <svg
                      aria-hidden
                      viewBox="0 0 20 20"
                      className="size-3.5 shrink-0 text-ink-faint"
                      fill="currentColor"
                    >
                      <path d="M7.2 4.2a.75.75 0 0 1 1.06 0l5.25 5.27a.75.75 0 0 1 0 1.06L8.26 15.8a.75.75 0 1 1-1.06-1.06L11.92 10 7.2 5.27a.75.75 0 0 1 0-1.06Z" />
                    </svg>
                  </Link>
                  <div className="mt-2 flex flex-wrap gap-2">
                    <ButtonLink href={`/clubs/${club.id}/books/${current.id}`} size="sm">
                      Discussion
                      {unread[current.id] ? <NewCount n={unread[current.id]} /> : null}
                    </ButtonLink>
                    <ButtonLink href={`/books/${current.book.id}#log`} size="sm" variant="secondary">
                      {myProgress ? "Log progress" : "Start reading"}
                    </ButtonLink>
                  </div>
                </div>
              </div>
            ) : (
              <div className="flex flex-col items-start gap-3">
                <div className="flex flex-col gap-1">
                  <p className="font-medium text-ink">No book picked yet</p>
                  <p className="text-sm text-ink-muted">
                    {isAdmin
                      ? "Choose the club's next read, or put a few up next."
                      : "An admin will pick the next read."}
                  </p>
                </div>
                {isAdmin && (
                  <ButtonLink href={`/books/add?club=${club.id}`} size="sm">
                    Choose a book
                  </ButtonLink>
                )}
              </div>
            )}

            {current && (isAdmin || current.finish_by) && (
              <>
                <div className="border-t border-line" />
                <ClubFinishBy
                  key={current.id}
                  clubId={club.id}
                  clubBookId={current.id}
                  title={current.book.title}
                  finishBy={current.finish_by}
                  today={today}
                  canEdit={isAdmin}
                />
              </>
            )}

            {/* A club that runs on a finish date and its comments needn't hear about meetings. */}
            {(next || isAdmin || !current?.finish_by) && <div className="border-t border-line" />}

            {next ? (
              <div className="flex flex-col gap-3">
                <Link
                  href={`/clubs/${club.id}/meetings/${next.id}`}
                  className="flex flex-col gap-0.5 hover:text-accent"
                >
                  <span className="text-xs font-semibold text-ink-muted">Next meeting</span>
                  <span className="font-medium">
                    {formatMeetingTime(next.starts_at, next.timezone, { withZone: true })}
                  </span>
                  <span className="text-sm text-ink-muted">
                    {next.title}
                    {next.location ? ` · ${next.location}` : ""}
                  </span>
                  <span className="text-xs text-ink-faint">{rsvpCounts(next.rsvps)}</span>
                </Link>
                <RsvpButtons
                  clubId={club.id}
                  meetingId={next.id}
                  mine={next.rsvps.find((r) => r.user_id === viewerId)?.response ?? null}
                />
              </div>
            ) : isAdmin || !current?.finish_by ? (
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex flex-col">
                  <span className="text-xs font-semibold text-ink-muted">Next meeting</span>
                  <span className="text-sm text-ink-muted">{noMeetingLine(isAdmin)}</span>
                </div>
                {isAdmin && (
                  <ButtonLink href={`/clubs/${club.id}/meetings/new`} size="sm" variant="secondary">
                    Schedule
                  </ButtonLink>
                )}
              </div>
            ) : null}
          </CardBody>
        </Card>

        <nav aria-label="More in this club">
          <Card className="overflow-hidden">
            <ul className="flex flex-col divide-y divide-line">
              {rows.map((row) => (
                <li key={row.href}>
                  <Link
                    href={row.href}
                    className="flex min-h-14 items-center gap-3 px-5 py-3 hover:bg-surface-sunken focus-visible:-outline-offset-2"
                  >
                    <span className="flex min-w-0 flex-1 flex-col">
                      <span className="text-sm font-semibold text-ink">{row.title}</span>
                      <span className="truncate text-xs text-ink-muted">{row.status}</span>
                    </span>
                    {row.badge && (
                      <span className="shrink-0 rounded-full bg-accent px-2 py-0.5 text-[11px] font-semibold text-accent-ink">
                        {row.badge}
                      </span>
                    )}
                    <svg
                      aria-hidden
                      viewBox="0 0 20 20"
                      className="size-4 shrink-0 text-ink-faint"
                      fill="none"
                      stroke="currentColor"
                      strokeWidth="2"
                    >
                      <path d="m8 5 5 5-5 5" strokeLinecap="round" strokeLinejoin="round" />
                    </svg>
                  </Link>
                </li>
              ))}
            </ul>
          </Card>
        </nav>
      </div>
    </>
  );
}

interface HubRow {
  href: string;
  title: string;
  status: string;
  badge?: string | null;
}
