import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";
import { notFound } from "next/navigation";
import { PersonLink } from "@/components/person-link";
import { BookCoverLink } from "@/components/book-links";
import { AskFirstButton } from "@/components/ui/ask-first";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { ClubShareHeader } from "@/components/club-share";
import { WishedBook } from "@/components/wished-book";
import { sharesOn, type ClubShowing } from "@/domain/club-showing";
import {
  BACK_QUESTION,
  backDetail,
  ballotOrder,
  howYouVoted,
  nominatedLine,
  nominatingHelp,
  nominators,
  onTheBallot,
  openVotingQuestion,
  votedLine,
  pointsLine,
  tieLine,
  winnerIsNews,
  winnerLine,
  type VoteMember,
} from "@/domain/book-vote";
import {
  getClub,
  getMembersProgress,
  getRoundDetail,
  getRounds,
  getVoteWishes,
  type ClubDetail,
  type NominationRow,
  type RoundDetail,
  type WishlistOverlap,
} from "@/lib/data";
import { cn } from "@/lib/cn";
import { getClubShowing } from "@/lib/club-showing";
import { getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { advanceRoundAction, cancelRoundAction, reopenNominationsAction, withdrawNominationAction } from "./actions";
import { Ballot } from "./ballot";
import { ChooseFromWishlists, WishedBooks, WishlistsLink } from "./from-wishlists";
import { Podium } from "./podium";
import { RoundAdmin } from "./round-admin";
import { StartRoundForm } from "./round-controls";
import { VoteSteps } from "./steps";
import { Winner, type ClubReading } from "./winner";
import { z } from "zod";

export const metadata: Metadata = { title: "Vote" };

const CANCEL_ROUND = { question: "Cancel this round?", detail: "Its nominations and votes are deleted.", confirmLabel: "Cancel round", danger: true };

type VotePerson = VoteMember & { src?: string | null };

/** How the count went. `named` when the winner is already over it, so its row needn't say so. */
function Results({ detail, named = false }: { detail: RoundDetail; named?: boolean }) {
  const byId = new Map(detail.nominations.map((n) => [n.id, n]));
  const max = Math.max(1, ...detail.results.map((r) => r.points));
  const tie = tieLine(
    detail.results.map((r) => ({ title: byId.get(r.nomination_id)?.book.title ?? "", points: r.points, lowest: r.lowest_place, firsts: r.first_place })),
  );
  return (
    <ol className="flex flex-col gap-3">
      {detail.results.map((r, i) => {
        const n = byId.get(r.nomination_id);
        if (!n) return null;
        return (
          <li key={r.nomination_id} className="flex items-center gap-3">
            <span className="w-5 text-sm text-ink-faint">{i + 1}</span>
            <BookCoverLink book={n.book} className="w-8" />
            <span className="flex min-w-0 flex-1 flex-col gap-1">
              <Link href={`/books/${n.book.id}`} className="text-sm font-medium hover:text-accent">
                {n.book.title}
              </Link>
              <span className="h-1.5 w-full overflow-hidden rounded-full bg-surface-sunken">
                <span className="bg-aurora block h-full rounded-full" style={{ width: `${(r.points / max) * 100}%` }} />
              </span>
              <span className="flex flex-wrap items-center gap-2 text-xs text-ink-muted tabular-nums">
                {i === 0 && !named && <Badge tone="success">Winner</Badge>}
                {pointsLine(r.points, r.first_place)}
              </span>
            </span>
          </li>
        );
      })}
      {tie && <p className="text-sm text-ink-muted">{tie}</p>}
      {detail.results[0] && (
        <p className="text-xs text-ink-faint">
          {detail.results[0].ballots} {detail.results[0].ballots === 1 ? "ballot" : "ballots"}. Ranked choice: with N
          books, a 1st place is worth N points, 2nd N−1, and so on.
        </p>
      )}
    </ol>
  );
}

/** A nominated book: open it to read about it, and see who suggested it and why. */
function Nominated({ nomination: n }: { nomination: NominationRow }) {
  return (
    <>
      <BookCoverLink book={n.book} className="w-10" />
      <span className="row-words flex flex-col">
        <Link href={`/books/${n.book.id}`} className="line-clamp-2 font-medium hover:text-accent">
          {n.book.title}
        </Link>
        <span className="truncate text-sm text-ink-muted">{n.book.authors.join(", ")}</span>
        <span className="text-sm text-ink-muted">
          {n.from_overlap ? (
            // Nobody's own nomination: the lists it's on put it here.
            (n.pitch ?? "From the wishlists")
          ) : (
            <>
              Nominated by{" "}
              <PersonLink username={n.nominator?.username} className="tap-target">
                {n.nominator?.display_name ?? "a member"}
              </PersonLink>
            </>
          )}
        </span>
        {n.pitch && !n.from_overlap && (
          <span className="text-sm text-ink-muted italic">“{n.pitch}”</span>
        )}
      </span>
    </>
  );
}

/** A round's title and what the step shows, for a step that's looked back at. */
function LookBack({ title, says, children }: { title: string; says: string; children?: ReactNode }) {
  return (
    <div className="flex flex-col gap-4 px-card py-card">
      <div className="flex flex-col gap-1">
        <CardTitle>{title}</CardTitle>
        <p className="text-sm text-ink-muted">{says}</p>
      </div>
      {children}
    </div>
  );
}

/** The Nominate step once nominations are over: the books, who suggested them and why. */
function NominatedBefore({ detail: { round, nominations } }: { detail: RoundDetail }) {
  return (
    <LookBack title={round.title} says={onTheBallot(round.status, nominations.length)}>
      <ul className="flex flex-col divide-y divide-line">
        {nominations.map((n) => (
          <li key={n.id} className="flex items-center gap-3 py-3">
            <Nominated nomination={n} />
          </li>
        ))}
      </ul>
    </LookBack>
  );
}

/** The Vote step once there's a winner: your own order, which only you see. */
function VotedBefore({ detail: { round, nominations, myBallot } }: { detail: RoundDetail }) {
  const byId = new Map(nominations.map((n) => [n.id, n]));
  const order = ballotOrder(null, myBallot ?? [], [...byId.keys()]).map((id) => byId.get(id)!);
  return (
    <LookBack title={round.title} says={howYouVoted(order[0]?.book.title)}>
      {order.length > 0 && (
        <div className="flex flex-col items-center gap-5 pt-2 text-center">
          <Podium order={order} />
        </div>
      )}
    </LookBack>
  );
}

/** The round that ended last. While it's news it's the last step lit, with what the club does next (winner.tsx). */
function LastRound({ detail, club, reading }: { detail: RoundDetail; club: ClubDetail; reading: ClubReading | null }) {
  const { round, nominations, results } = detail;
  const chosen = nominations.find((n) => n.book_id === round.winner_book_id);
  const ballots = results[0]?.ballots ?? 0;
  if (!chosen) {
    return (
      <Card>
        <CardHeader>
          <CardTitle>Last round: {round.title}</CardTitle>
        </CardHeader>
        <CardBody>
          <p className="text-sm text-ink-muted">No votes were cast.</p>
        </CardBody>
      </Card>
    );
  }
  const place = club.currentBooks.find((b) => b.book.id === chosen.book_id)?.status;
  if (reading) {
    const winner = (
      <Winner
        club={club}
        book={chosen.book}
        // Where it is has a place of its own there.
        picked={`${round.title}. ${winnerLine({ ballots, nominations: nominations.length, place: undefined })}`}
        ballots={ballots}
        reading={reading}
      >
        {ballots > 0 && <Results detail={detail} named />}
      </Winner>
    );
    return (
      <Card>
        <VoteSteps status="closed" views={[<NominatedBefore key="nominate" detail={detail} />, <VotedBefore key="vote" detail={detail} />, winner]} />
      </Card>
    );
  }
  return (
    <Card>
      <CardHeader>
        <div className="flex flex-col gap-1">
          <CardTitle>Last round: {round.title}</CardTitle>
          <p className="text-sm text-ink-muted">{winnerLine({ ballots, nominations: nominations.length, place })}</p>
        </div>
      </CardHeader>
      <CardBody>
        {ballots > 0 ? (
          <Results detail={detail} />
        ) : (
          <div className="flex items-center gap-3">
            <BookCoverLink book={chosen.book} className="w-10" />
            <Link href={`/books/${chosen.book.id}`} className="font-medium hover:text-accent">
              {chosen.book.title}
            </Link>
          </div>
        )}
      </CardBody>
    </Card>
  );
}

/**
 * The open round: its name and what to do now, with "Share" for whoever may show it to
 * people outside the club. The ballot says what to do itself, since that changes with each tap.
 */
function RoundHeader({ club, round, help, showing }: { club: ClubDetail; round: RoundDetail["round"]; help?: string; showing: ClubShowing | null }) {
  const title = (
    <div className="flex min-w-0 flex-col gap-1">
      <CardTitle>{round.title}</CardTitle>
      {help && <p className="text-sm text-ink-muted">{help}</p>}
    </div>
  );
  return showing && sharesOn("vote", showing) ? (
    <ClubShareHeader clubId={club.id} clubName={club.name} showing={showing}>
      {title}
    </ClubShareHeader>
  ) : (
    <CardHeader>{title}</CardHeader>
  );
}

/**
 * No round open: what the club wants to read, from the wishlists. An admin ticks books and
 * starts the round with them; everyone else sees what could be up next.
 */
function NoRound({
  club,
  isAdmin,
  books,
  lists,
  mine,
}: {
  club: ClubDetail;
  isAdmin: boolean;
  books: WishlistOverlap[];
  lists: number;
  mine: boolean;
}) {
  return (
    <Card>
      <CardHeader>
        <div className="flex flex-col gap-1">
          <CardTitle>{isAdmin ? "Start a round" : "No round open"}</CardTitle>
          <p className="text-sm text-ink-muted">
            {isAdmin
              ? books.length > 0
                ? "Pick what to vote on, from your wishlists. Everyone can add more before voting opens."
                : "Members suggest books, then you open voting."
              : books.length > 0
                ? "An admin starts the next one. This is what the club wants to read so far."
                : "An admin can start the next round."}
          </p>
        </div>
      </CardHeader>
      <CardBody className="flex flex-col gap-4">
        {isAdmin ? (
          <StartRoundForm
            clubId={club.id}
            books={books.map((b) => ({
              id: b.book_id,
              title: b.title,
              shared: b.wanted_count > 1,
              row: <WishedBook book={b} club={club} lists={lists} />,
            }))}
          />
        ) : (
          books.length > 0 && <WishedBooks books={books} club={club} lists={lists} />
        )}
        <div className="flex flex-wrap gap-x-4 gap-y-1">
          <WishlistsLink club={club} mine={mine} />
          {isAdmin && (
            <ButtonLink href={`/clubs/${club.id}/books`} size="sm" variant="ghost" edge="start">
              Choose a book without a vote
            </ButtonLink>
          )}
        </div>
      </CardBody>
    </Card>
  );
}

/** Who has nominated, faces lit, and who it's waiting on. */
function Turns({ people, nominations, me }: { people: VotePerson[]; nominations: NominationRow[]; me: string | undefined }) {
  const { done, waiting } = nominators(people, nominations);
  return (
    <div className="flex items-center gap-3">
      <span className="flex shrink-0 gap-1" aria-hidden>
        {[...done, ...waiting].slice(0, 6).map((p) => (
          <Avatar key={p.id} name={p.name} src={p.src} size="sm" className={done.includes(p) ? "" : "opacity-35"} />
        ))}
      </span>
      <span className="text-sm text-ink-muted">{nominatedLine(people, nominations, me)}</span>
    </div>
  );
}

export default async function VotePage({ params }: PageProps<"/clubs/[clubId]/vote">) {
  const { clubId } = await params;
  // A malformed id would make the list queries throw (500) before the club check runs.
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, rounds, viewer] = await Promise.all([getClub(clubId), getRounds(clubId), getViewer()]);
  if (!club) notFound();
  const isAdmin = club.myRole !== "member";
  const open = rounds.find((r) => r.status !== "closed");
  const lastClosed = rounds.find((r) => r.status === "closed");
  // Until voting opens there are books to choose, so the wishlists' books stay on the page.
  const choosing = open?.status !== "voting";
  // Together: these were up to four trips to the database, one after another.
  const [openDetail, lastDetail, { books, lists }, showing] = await Promise.all([
    open ? getRoundDetail(open) : null,
    lastClosed ? getRoundDetail(lastClosed) : null,
    choosing ? getVoteWishes(club) : { books: [], lists: [] },
    open ? getClubShowing(clubId) : null,
  ]);
  const mine = lists.some((s) => s.user_id === viewer?.id);
  const myNominations =
    openDetail?.nominations.filter((n) => n.nominated_by === viewer?.id && !n.from_overlap).length ?? 0;
  const perMember = openDetail?.round.nominations_per_member ?? 0;
  const canNominate = myNominations < perMember;
  const people = club.members.map((m) => ({ id: m.user_id, name: m.profile?.display_name ?? "Member", src: m.profile?.avatar_url, isAdmin: m.role !== "member" }));
  const winner = !openDetail && lastDetail?.round.winner_book_id;
  const winnerLeads = winner && winnerIsNews(lastDetail.round.closed_at, club.currentBooks.find((b) => b.book_id === winner)?.status);
  const current = club.currentBooks.find((b) => b.status === "current");
  const reading: ClubReading | null = winnerLeads
    ? {
        viewerId: viewer?.id ?? null,
        progress: current ? await getMembersProgress(current.book_id, club.members.map((m) => m.user_id)) : [],
        timeZone: await getViewerTimeZone(),
      }
    : null;

  // The step the round is at.
  const now = openDetail && (
    <>
      <RoundHeader
        club={club}
        round={openDetail.round}
        help={openDetail.round.status === "voting" ? undefined : nominatingHelp(perMember, people, viewer?.id)}
        showing={showing}
      />
      <div className={cn("flex flex-col gap-6 px-card pb-card", openDetail.round.status === "voting" ? "pt-1" : "pt-card")}>
        {openDetail.round.status === "nominating" && (
          <>
            {openDetail.nominations.length === 0 ? (
              <EmptyState title="No nominations yet">Be the first to suggest something.</EmptyState>
            ) : (
              <ul className="flex flex-col divide-y divide-line">
                {openDetail.nominations.map((n) => (
                  <li key={n.id} className="flex flex-wrap items-center gap-3 py-3 [&>button]:ml-auto">
                    <Nominated nomination={n} />
                    {n.nominated_by === viewer?.id && !n.from_overlap ? (
                      <form action={withdrawNominationAction} className="ml-auto">
                        <input type="hidden" name="clubId" value={club.id} />
                        <input type="hidden" name="nominationId" value={n.id} />
                        <Button type="submit" size="sm" variant="ghost" edge="end">
                          Withdraw
                        </Button>
                      </form>
                    ) : (
                      // Someone else's, or the club's: only an admin can, and it asks first.
                      isAdmin && (
                        <AskFirstButton
                          label="Remove"
                          ariaLabel={`Remove ${n.book.title}`}
                          edge="end"
                          question={`Remove ${n.book.title}?`}
                          detail={
                            n.from_overlap
                              ? "It's here from the club's wishlists."
                              : `${n.nominator?.display_name ?? "Another member"} nominated it.`
                          }
                          confirmLabel="Remove"
                          danger
                          action={withdrawNominationAction}
                          fields={{ clubId: club.id, nominationId: n.id }}
                        />
                      )
                    )}
                  </li>
                ))}
              </ul>
            )}
            <Turns people={people} nominations={openDetail.nominations} me={viewer?.id} />
            <div className="flex flex-wrap items-center gap-3">
              {canNominate ? (
                <ButtonLink href={`/books/add?club=${club.id}&round=${openDetail.round.id}`} size="sm">
                  Nominate a book
                </ButtonLink>
              ) : (
                <span className="text-sm text-ink-muted">
                  You&apos;ve used your nominations. Withdraw one to choose another.
                </span>
              )}
              <span className="text-xs text-ink-faint">
                {myNominations} of {perMember} used
              </span>
            </div>
          </>
        )}

        {openDetail.round.status === "voting" && (
          <Ballot
            clubId={club.id}
            roundId={openDetail.round.id}
            viewerId={viewer?.id ?? ""}
            nominations={openDetail.nominations}
            initial={openDetail.myBallot}
            voted={{ count: openDetail.voted, members: people.length }}
            isAdmin={isAdmin}
          />
        )}

        {isAdmin && openDetail.round.status === "voting" && (
          <RoundAdmin
            fields={{ clubId: club.id, roundId: openDetail.round.id, from: "voting" }}
            ready={openDetail.voted >= people.length}
            next={{
              question: "Close voting and pick the winner?",
              detail: `${votedLine(openDetail.voted, people.length)} Nobody can vote after this, and the winner becomes one of the club's books.`,
              confirmLabel: "Close voting",
              action: advanceRoundAction,
            }}
            back={{ question: BACK_QUESTION, detail: backDetail(openDetail.voted), confirmLabel: "Go back", action: reopenNominationsAction }}
            cancel={{ ...CANCEL_ROUND, action: cancelRoundAction }}
          />
        )}
        {isAdmin && openDetail.round.status === "nominating" && (
          <RoundAdmin
            fields={{ clubId: club.id, roundId: openDetail.round.id, from: "nominating" }}
            ready={nominators(people, openDetail.nominations).waiting.length === 0}
            next={{ ...openVotingQuestion(people, openDetail.nominations, viewer?.id), confirmLabel: "Open voting", action: advanceRoundAction }}
            cancel={{ ...CANCEL_ROUND, action: cancelRoundAction }}
          />
        )}
      </div>
    </>
  );

  return (
    <>
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title="Pick the next book"
        description="Nominate, rank, and let the count decide."
      />
      <div className="flex flex-col gap-6">
        {lastDetail && reading && <LastRound detail={lastDetail} club={club} reading={reading} />}
        {!openDetail ? (
          <NoRound club={club} isAdmin={isAdmin} books={books} lists={lists.length} mine={mine} />
        ) : (
          <Card>
            <VoteSteps
              // The step it's at leads again once the round moves on.
              key={openDetail.round.id + openDetail.round.status}
              status={openDetail.round.status}
              views={openDetail.round.status === "voting" ? [<NominatedBefore key="nominate" detail={openDetail} />, now] : [now]}
            />
          </Card>
        )}

        {openDetail?.round.status === "nominating" && (
          <ChooseFromWishlists
            club={club}
            roundId={openDetail.round.id}
            books={books}
            lists={lists.length}
            mine={mine}
            canNominate={canNominate}
          />
        )}

        {lastDetail && !reading && <LastRound detail={lastDetail} club={club} reading={null} />}
      </div>
    </>
  );
}
