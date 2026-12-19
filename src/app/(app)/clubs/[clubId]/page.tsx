import type { Metadata } from "next";
import { Chevron } from "@/components/arrange-menu";
import { SharePictureButton } from "@/components/share-picture";
import { shareCardFileName } from "@/domain/share-card";
import { notFound } from "next/navigation";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { AuthorLinks } from "@/components/author-links";
import { BookCover } from "@/components/ui/book-cover";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { ClubEmblem, ClubMotto } from "@/components/club-look";
import Link from "next/link";
import { ButtonLink, Button, buttonClasses } from "@/components/ui/button";
import { Popover } from "@/components/ui/popover";
import { ProgressBar } from "@/components/ui/progress";
import { formatMeetingTime } from "@/domain/meetings";
import { describeProgress } from "@/domain/progress";
import { PollCard, isPollOpen } from "@/components/poll-card";
import { describeInMyFormat } from "@/domain/chapters";
import { Leaderboard, RaceLine, type RacePerson } from "@/components/race-line";
import { ClubQuestBars, ClubSeals } from "@/components/league";
import { getClubQuests } from "@/lib/competition";
import { ClubGoalProgress } from "@/components/club-goal";
import { clubGoalPath } from "@/domain/club-goals";
import { dayKey } from "@/domain/stats";
import { getClubGoal } from "@/lib/club-goals";
import { getClubSuperlatives } from "@/lib/club-superlatives";
import { ClubSuperlativesCard } from "@/components/club-superlatives";
import { countOpenReports, getBookChapters, getClub, getClubLeaderboard, getClubRace, getClubWishlists, getFinishedClubBooks, getMembersProgress, getPolls, getReadingNow, getRounds, getWishlistOverlap } from "@/lib/data";
import { getClubInviteOptions, getClubPendingInvites } from "@/lib/club-invites";
import { getViewerTimeZone } from "@/lib/time-zone";
import { getClubDiscussionUnread, markSeen } from "@/lib/notifications";
import { getViewer } from "@/lib/supabase/server";
import { setClubBookStatusAction } from "../actions";
import { InvitePanel } from "./invite-panel";
import { RsvpButtons, rsvpCounts } from "./meetings/rsvp-buttons";

const menuItem =
  "flex w-full items-center gap-3 rounded-lg px-3 py-2 text-left text-sm font-medium text-ink hover:bg-surface-sunken focus-visible:bg-surface-sunken focus-visible:-outline-offset-2";

export const metadata: Metadata = { title: "Club" };

export default async function ClubPage({ params }: PageProps<"/clubs/[clubId]">) {
  const { clubId } = await params;
  const seen = markSeen({ club: clubId });
  const club = await getClub(clubId);
  if (!club) notFound();
  const isAdmin = club.myRole !== "member";
  const current = club.currentBooks.find((cb) => cb.status === "current");
  const upNext = club.currentBooks.filter((cb) => cb.status === "upcoming");
  const memberIds = club.members.map((m) => m.user_id);
  // One round of queries once the club is known (these used to run in four steps).
  const [viewer, progress, chapterData, polls, rounds, overlaps, wishlists, race, board, readingNow, openReports, inviteFriends, pendingInvites, quests, finished, unread, goal, timeZone, superlatives] =
    await Promise.all([
      getViewer(),
      current ? getMembersProgress(current.book_id, memberIds) : Promise.resolve([]),
      current ? getBookChapters(current.book_id) : Promise.resolve(null),
      getPolls(club.id, 5),
      getRounds(club.id),
      getWishlistOverlap(club.id),
      getClubWishlists(club.id),
      current ? getClubRace(current.id) : Promise.resolve([]),
      getViewerTimeZone().then((tz) => getClubLeaderboard(club.id, tz)),
      getReadingNow(memberIds),
      isAdmin ? countOpenReports(club.id) : Promise.resolve(0),
      isAdmin ? getClubInviteOptions(club.id) : Promise.resolve([]),
      isAdmin ? getClubPendingInvites(club.id) : Promise.resolve([]),
      getClubQuests(club.id),
      getFinishedClubBooks(club.id),
      getClubDiscussionUnread(club.id),
      getClubGoal(club.id),
      getViewerTimeZone(),
      getClubSuperlatives(club.id),
    ]);
  const myProgress = progress.find((p) => p.user_id === viewer?.id);
  const chapters = chapterData?.chapters ?? [];
  // Where others are, in the viewer's own format ("Ch. 12 · about p. 210 in yours").
  const inMyFormat = (percent: number) =>
    myProgress
      ? describeInMyFormat(percent, {
          chapters,
          viewerPercent: myProgress.status === "finished" || !myProgress.spoiler_shield ? 100 : myProgress.progress_percent,
          viewerFormat: myProgress.format,
          viewerPages: myProgress.total_pages,
          viewerSeconds: myProgress.total_seconds,
        })
      : null;
  const people = new Map<string, RacePerson>(
    club.members
      .filter((m) => m.profile)
      .map((m) => [m.user_id, { id: m.user_id, username: m.profile!.username, display_name: m.profile!.display_name, avatar_url: m.profile!.avatar_url }]),
  );
  const readingIds = new Set(readingNow.map((r) => r.user.id));
  const bringingWishlist = wishlists.some((w) => w.user_id === viewer?.id);
  const openPolls = polls.filter((p) => isPollOpen(p)).slice(0, 2);
  const openRound = rounds.find((r) => r.status !== "closed");
  // An idle "No round open" row next to a live poll reads as broken: while a poll is
  // running and no vote round is, the poll stands in for the vote and the row folds
  // into a quiet "Book vote" link beside "All polls".
  const showVoteRow = Boolean(openRound) || openPolls.length === 0;
  // Past books: any with unread comments first, then the most recent, five at most.
  const pastBooks = [...finished].sort((a, b) => Number(Boolean(unread[b.id])) - Number(Boolean(unread[a.id]))).slice(0, 5);
  const morePast = finished.length - pastBooks.length;
  const memberName = (id: string) => club.members.find((m) => m.user_id === id)?.profile?.display_name ?? "Member";

  await seen;
  return (
    <>
      <PageHeader
        eyebrow={`Club · ${club.members.length} ${club.members.length === 1 ? "member" : "members"}`}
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
      {quests.some((q) => q.completed_at) && (
        <div className="pb-8">
          <ClubSeals quests={quests} />
        </div>
      )}

      {goal && (goal.target || goal.can_edit) && (
        // The club's goal for the year: progress when one is set, an offer to set one for admins.
        <Card id="goal" className="mb-10">
          <CardBody className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            {goal.kind && goal.target ? (
              <ClubGoalProgress
                goal={{ kind: goal.kind, target: goal.target, progress: goal.progress, year: goal.year, my_amount: goal.my_amount }}
                today={dayKey(new Date(), timeZone)}
              />
            ) : (
              <div className="flex flex-col gap-1">
                <p className="font-medium text-ink">Set a {goal.year} club goal</p>
                <p className="text-sm text-ink-muted">A number of books or pages to read together. Everyone&apos;s reading adds to it.</p>
              </div>
            )}
            <ButtonLink href={clubGoalPath(club.id)} size="sm" variant={goal.target ? "ghost" : "primary"} className="self-start sm:self-center">
              {goal.target ? "See the goal" : "Set a goal"}
            </ButtonLink>
          </CardBody>
        </Card>
      )}

      {/* Four sections in the order a club runs: the book, the meeting, what is next, the people. */}
      <div className="flex flex-col gap-10">
      {/* On a laptop the book sits beside the meeting and the vote, so the meeting isn't two
          screens down a single column; People runs the full width under them. The right-hand
          stack is its own column, so a short card never leaves a gap beside the tall book
          card. On a phone the wrapper vanishes (`contents`) and it is one column, 1 to 4. */}
      <div className="flex flex-col gap-10 lg:grid lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] lg:items-start lg:gap-x-8">
      <section aria-labelledby="club-book" className="flex flex-col gap-3">
        <h2 id="club-book" className="flex items-baseline gap-2 font-display text-2xl font-semibold tracking-tight">
          <span className="text-base text-ink-faint tabular-nums">1</span>
          This book
        </h2>
        <Card>
          <CardHeader>
            <CardTitle>{current ? "Reading now" : "Pick a book"}</CardTitle>
            {isAdmin &&
              (current ? (
                // Mid-book, picking another is rare and replacing finishes the current one:
                // keep it, quieter, with the two choices spelled out.
                <Popover
                  ariaLabel="Choose a book: add one up next, or replace the current book"
                  buttonClassName={buttonClasses({ variant: "ghost", size: "sm" })}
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
                <div className="flex gap-4">
                  <BookCover title={current.book.title} authors={current.book.authors} src={current.book.cover_url} className="w-20" />
                  <div className="flex min-w-0 flex-col gap-1">
                    <Link href={`/books/${current.book.id}`} className="font-display text-xl font-semibold hover:text-accent">
                      {current.book.title}
                    </Link>
                    <span className="text-sm text-ink-muted">
                      <AuthorLinks authors={current.book.authors} />
                    </span>
                    {current.finish_by && (
                      <span className="text-sm text-ink-faint">
                        Finish by {new Date(current.finish_by).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" })}
                      </span>
                    )}
                    <div className="mt-2 flex flex-wrap gap-2">
                      <ButtonLink
                        href={`/clubs/${club.id}/books/${current.id}`}
                        size="sm"
                      >
                        Discussion
                        {unread[current.id] ? <NewCount n={unread[current.id]} /> : null}
                      </ButtonLink>
                      <ButtonLink href={`/books/${current.book.id}#log`} size="sm" variant="secondary">
                        {myProgress ? "Log progress" : "Start reading"}
                      </ButtonLink>
                      {isAdmin && (
                        <form action={setClubBookStatusAction}>
                          <input type="hidden" name="clubId" value={club.id} />
                          <input type="hidden" name="clubBookId" value={current.id} />
                          <input type="hidden" name="status" value="finished" />
                          <Button type="submit" size="sm" variant="secondary">
                            Mark finished
                          </Button>
                        </form>
                      )}
                    </div>
                  </div>
                </div>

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
                            <span className="truncate">{memberName(p.user_id)}</span>
                            <ProgressBar value={p.progress_percent} label={`${memberName(p.user_id)}'s progress`} />
                            <span className="flex flex-col items-end text-right text-xs text-ink-faint">
                              <span>{describeProgress(p.format, p.progress_percent)}</span>
                              {p.user_id !== viewer?.id && inMyFormat(p.progress_percent) && <span>{inMyFormat(p.progress_percent)}</span>}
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
        {pastBooks.length > 0 && (
          <Card>
            <CardBody className="flex flex-col gap-3">
              <h3 className="text-sm font-semibold text-ink-muted">Past books</h3>
              <ul className="flex flex-col gap-3">
                {pastBooks.map((cb) => (
                  <li key={cb.id} className="flex items-center gap-3">
                    <BookCover title={cb.book.title} authors={cb.book.authors} src={cb.book.cover_url} className="w-10" />
                    <Link href={`/books/${cb.book.id}`} className="flex min-w-0 flex-1 flex-col hover:text-accent">
                      <span className="truncate font-medium">{cb.book.title}</span>
                      <span className="truncate text-sm text-ink-muted">{cb.book.authors.join(", ")}</span>
                    </Link>
                    <ButtonLink
                      href={`/clubs/${club.id}/books/${cb.id}`}
                      size="sm"
                      variant={unread[cb.id] ? "secondary" : "ghost"}
                    >
                      Discussion
                      {unread[cb.id] ? <NewCount n={unread[cb.id]} /> : null}
                    </ButtonLink>
                  </li>
                ))}
              </ul>
              {morePast > 0 && (
                <p className="text-xs text-ink-faint">
                  {morePast} older {morePast === 1 ? "book" : "books"} not shown
                </p>
              )}
            </CardBody>
          </Card>
        )}
      </section>

      <div className="contents lg:flex lg:flex-col lg:gap-10">
      <section aria-labelledby="club-meeting" className="flex flex-col gap-3">
        <h2 id="club-meeting" className="flex items-baseline gap-2 font-display text-2xl font-semibold tracking-tight">
          <span className="text-base text-ink-faint tabular-nums">2</span>
          Next meeting
        </h2>
        <Card>
          <CardHeader>
            <CardTitle>{club.meetings.length ? "Upcoming" : "Nothing scheduled yet"}</CardTitle>
            <span className="flex gap-1">
              <ButtonLink href={`/clubs/${club.id}/meetings`} variant="ghost" size="sm">
                All
              </ButtonLink>
              {isAdmin && (
                <ButtonLink href={`/clubs/${club.id}/meetings/new`} variant="secondary" size="sm">
                  Schedule
                </ButtonLink>
              )}
            </span>
          </CardHeader>
          <CardBody className="pt-1">
            {club.meetings.length === 0 ? (
              <EmptyState title="Nothing scheduled">
                {isAdmin ? "Schedule the next meeting and members can RSVP." : "An admin will schedule the next one."}
              </EmptyState>
            ) : (
              <ul className="flex flex-col divide-y divide-line">
                {club.meetings.map((m) => (
                  <li key={m.id} className="flex flex-col gap-3 py-4 sm:flex-row sm:items-center sm:justify-between">
                    <Link href={`/clubs/${club.id}/meetings/${m.id}`} className="flex flex-col gap-0.5 hover:text-accent">
                      <span className="font-medium">{m.title}</span>
                      <span className="text-sm text-ink-muted">
                        {formatMeetingTime(m.starts_at, m.timezone, { withZone: true })}
                        {m.location ? ` · ${m.location}` : ""}
                      </span>
                      <span className="text-xs text-ink-faint">{rsvpCounts(m.rsvps)}</span>
                    </Link>
                    <RsvpButtons
                      clubId={club.id}
                      meetingId={m.id}
                      mine={m.rsvps.find((r) => r.user_id === viewer?.id)?.response ?? null}
                    />
                  </li>
                ))}
              </ul>
            )}
          </CardBody>
        </Card>
      </section>

      <section aria-labelledby="club-next" className="flex flex-col gap-3">
        <h2 id="club-next" className="flex items-baseline gap-2 font-display text-2xl font-semibold tracking-tight">
          <span className="text-base text-ink-faint tabular-nums">3</span>
          Choosing the next book
        </h2>
        <Card>
          <CardHeader>
            <CardTitle>Vote, wishlists and polls</CardTitle>
          </CardHeader>
          <CardBody className="flex flex-col gap-5">
            {showVoteRow && (
              <div className="flex items-center justify-between gap-3">
                <div className="flex flex-col">
                  <span className="text-sm font-medium">Next book vote</span>
                  <span className="text-xs text-ink-muted">
                    {openRound
                      ? openRound.status === "nominating"
                        ? `${openRound.title}: nominations open`
                        : `${openRound.title}: voting open`
                      : "No round open"}
                  </span>
                </div>
                <ButtonLink href={`/clubs/${club.id}/vote`} size="sm" variant={openRound ? "primary" : "secondary"}>
                  {openRound ? (openRound.status === "voting" ? "Vote" : "Nominate") : "View"}
                </ButtonLink>
              </div>
            )}
            <div className="flex items-center justify-between gap-3">
              <div className="flex flex-col">
                <span className="text-sm font-medium">Wishlist overlap</span>
                <span className="text-xs text-ink-muted">
                  {overlaps.length
                    ? `${overlaps.length} ${overlaps.length === 1 ? "book" : "books"} on 2+ lists${overlaps[0] ? `, top: ${overlaps[0].title}` : ""}`
                    : `${wishlists.length} ${wishlists.length === 1 ? "list" : "lists"} brought`}
                </span>
              </div>
              <ButtonLink href={`/clubs/${club.id}/wishlists`} size="sm" variant="secondary">
                {bringingWishlist ? "See overlap" : "Bring yours"}
              </ButtonLink>
            </div>
            {viewer &&
              openPolls.map((poll) => (
                <div key={poll.id} className="border-t border-line pt-4">
                  <PollCard poll={poll} clubId={club.id} viewerId={viewer.id} canManage={false} />
                </div>
              ))}
            <div className="flex flex-wrap gap-1">
              <ButtonLink href={`/clubs/${club.id}/polls`} size="sm" variant="ghost">
                {openPolls.length ? "All polls" : "Start a poll"}
              </ButtonLink>
              {!showVoteRow && (
                <ButtonLink href={`/clubs/${club.id}/vote`} size="sm" variant="ghost">
                  Book vote
                </ButtonLink>
              )}
            </div>
          </CardBody>
        </Card>

        {upNext.length > 0 && (
          <Card>
            <CardBody className="flex flex-col gap-3">
                <h3 className="text-sm font-semibold text-ink-muted">Up next</h3>
                <ul className="flex flex-col gap-3">
                  {upNext.map((cb) => (
                    <li key={cb.id} className="flex items-center gap-3">
                      <BookCover title={cb.book.title} authors={cb.book.authors} src={cb.book.cover_url} className="w-10" />
                      <Link href={`/books/${cb.book.id}`} className="flex min-w-0 flex-1 flex-col hover:text-accent">
                        <span className="truncate font-medium">{cb.book.title}</span>
                        <span className="truncate text-sm text-ink-muted">{cb.book.authors.join(", ")}</span>
                      </Link>
                      {isAdmin && (
                        <span className="flex gap-1">
                          <form action={setClubBookStatusAction}>
                            <input type="hidden" name="clubId" value={club.id} />
                            <input type="hidden" name="clubBookId" value={cb.id} />
                            <input type="hidden" name="status" value="current" />
                            <Button type="submit" size="sm" variant="ghost">
                              Start
                            </Button>
                          </form>
                          <form action={setClubBookStatusAction}>
                            <input type="hidden" name="clubId" value={club.id} />
                            <input type="hidden" name="clubBookId" value={cb.id} />
                            <input type="hidden" name="status" value="remove" />
                            <Button type="submit" size="sm" variant="ghost">
                              Remove
                            </Button>
                          </form>
                        </span>
                      )}
                    </li>
                  ))}
                </ul>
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
            </CardBody>
          </Card>
        )}
      </section>
      </div>
      </div>

      <section aria-labelledby="club-people" className="flex flex-col gap-3">
        <h2 id="club-people" className="flex items-baseline gap-2 font-display text-2xl font-semibold tracking-tight">
          <span className="text-base text-ink-faint tabular-nums">4</span>
          People
        </h2>
        {superlatives.enabled && <ClubSuperlativesCard state={superlatives} people={people} viewerId={viewer?.id ?? null} clubId={club.id} />}
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
        <Card>
          <CardHeader>
            <CardTitle>Leaderboard</CardTitle>
            <span className="text-xs text-ink-faint">This week</span>
          </CardHeader>
          <CardBody className="pt-1">
            <Leaderboard rows={board} people={people} viewerId={viewer?.id ?? null} />
          </CardBody>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Members</CardTitle>
            <Link href={`/clubs/${club.id}/settings`} className="tap-target text-sm text-ink-muted hover:text-ink">
              {isAdmin ? "Manage" : "Settings"}
            </Link>
          </CardHeader>
          <CardBody>
            <ul className="flex flex-col gap-3">
              {club.members.map((m) => {
                const name = m.profile?.display_name ?? "Former member";
                return (
                  <li key={m.user_id} className="flex items-center gap-3">
                    <Link
                      href={m.profile ? `/people/${m.profile.username}` : "#"}
                      className="flex min-w-0 flex-1 items-center gap-3 hover:text-accent"
                    >
                      <Avatar name={name} src={m.profile?.avatar_url} size="sm" />
                      <span className="flex min-w-0 flex-col">
                        <span className="truncate text-sm font-medium">{name}</span>
                        {m.profile && <span className="truncate text-xs text-ink-faint">@{m.profile.username}</span>}
                      </span>
                    </Link>
                    {m.role !== "member" && (
                      <Badge tone={m.role === "owner" ? "accent" : "neutral"} className="capitalize">{m.role}</Badge>
                    )}
                  </li>
                );
              })}
            </ul>
          </CardBody>
        </Card>
        </div>
        {!superlatives.enabled && <ClubSuperlativesCard state={superlatives} people={people} viewerId={viewer?.id ?? null} clubId={club.id} />}
        {isAdmin && (
          // id="invite": Home's "Invite your club" button lands here.
          <div id="invite" className="scroll-mt-24">
          <InvitePanel
            clubId={club.id}
            invites={club.invites}
            canGrantAdmin={club.myRole === "owner"}
            friends={inviteFriends}
            pending={pendingInvites}
          />
          </div>
        )}
        {isAdmin && (
        <ButtonLink href={`/clubs/${club.id}/reports`} variant="secondary" size="sm" className="self-start">
          Reports{openReports ? ` (${openReports})` : ""}
        </ButtonLink>
        )}
      </section>
      </div>
    </>
  );
}

/** "3 new" on a Discussion button: unread comments and replies in that book's discussion. */
function NewCount({ n }: { n: number }) {
  return (
    // Read out as part of the button: "Discussion 2 new".
    <span className="ml-1.5 rounded-full bg-accent px-1.5 py-px text-[11px] font-semibold leading-4 text-bg tabular-nums">
      {n > 99 ? "99+" : n} new
    </span>
  );
}
