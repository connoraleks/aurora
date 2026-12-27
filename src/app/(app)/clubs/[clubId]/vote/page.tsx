import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { PersonLink } from "@/components/person-link";
import { BookCoverLink } from "@/components/book-links";
import { Badge } from "@/components/ui/badge";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { WishedBook } from "@/components/wished-book";
import {
  getClub,
  getClubWishlists,
  getRoundDetail,
  getRounds,
  getVoteBooks,
  type ClubDetail,
  type ClubWishlistShare,
  type RoundDetail,
  type WishlistOverlap,
} from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { cancelRoundAction, withdrawNominationAction } from "./actions";
import { Ballot } from "./ballot";
import { AdvanceRoundButton, StartRoundForm } from "./round-controls";
import { z } from "zod";

export const metadata: Metadata = { title: "Vote" };

const STATUS_COPY = {
  nominating: { badge: "Nominating", help: "Suggest books for the club. When everyone's had a say, an admin opens voting." },
  voting: { badge: "Voting", help: "Rank the books, favorite first. Results stay hidden until the round closes." },
  closed: { badge: "Closed", help: "" },
} as const;

function Results({ detail }: { detail: RoundDetail }) {
  const byId = new Map(detail.nominations.map((n) => [n.id, n]));
  const max = Math.max(1, ...detail.results.map((r) => r.points));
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
              <span className="flex items-center gap-2 text-sm font-medium">
                <Link href={`/books/${n.book.id}`} className="hover:text-accent">
                  {n.book.title}
                </Link>
                {i === 0 && <Badge tone="success">Winner</Badge>}
              </span>
              <span className="h-1.5 w-full overflow-hidden rounded-full bg-surface-sunken">
                <span className="bg-aurora block h-full rounded-full" style={{ width: `${(r.points / max) * 100}%` }} />
              </span>
            </span>
            <span className="text-xs text-ink-muted tabular-nums">
              {r.points} pts · {r.first_place} first
            </span>
          </li>
        );
      })}
      {detail.results[0] && (
        <p className="text-xs text-ink-faint">
          {detail.results[0].ballots} {detail.results[0].ballots === 1 ? "ballot" : "ballots"}. Ranked choice: with N books, a
          1st place is worth N points, 2nd N−1, and so on.
        </p>
      )}
    </ol>
  );
}

/**
 * No round open: what the club wants to read, from the wishlists. An admin ticks books and
 * starts the round with them; everyone else sees what could be up next.
 */
function NoRound({
  club,
  isAdmin,
  viewerId,
  books,
  shares,
}: {
  club: ClubDetail;
  isAdmin: boolean;
  viewerId: string | null;
  books: WishlistOverlap[];
  shares: ClubWishlistShare[];
}) {
  // Shares from people who left don't count.
  const lists = shares.filter((s) => club.members.some((m) => m.user_id === s.user_id));
  const mine = lists.some((s) => s.user_id === viewerId);
  const row = (b: WishlistOverlap) => <WishedBook book={b} club={club} lists={lists.length} />;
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
            books={books.map((b) => ({ id: b.book_id, title: b.title, shared: b.wanted_count > 1, row: row(b) }))}
          />
        ) : (
          books.length > 0 && (
            <ul className="grid grid-cols-1 gap-x-8 lg:grid-cols-2">
              {books.map((b) => (
                <li key={b.book_id} className="flex min-w-0 items-center gap-3 border-b border-line py-3">
                  {row(b)}
                </li>
              ))}
            </ul>
          )
        )}
        <ButtonLink href={`/clubs/${club.id}/wishlists`} size="sm" variant="ghost" edge="start" className="self-start">
          {mine ? "See everyone's wishlists" : "Bring your wishlist, and its books show here"}
        </ButtonLink>
      </CardBody>
    </Card>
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
  // Together: these were up to four trips to the database, one after another.
  const [openDetail, lastDetail, books, shares] = await Promise.all([
    open ? getRoundDetail(open) : null,
    lastClosed ? getRoundDetail(lastClosed) : null,
    open ? [] : getVoteBooks(clubId),
    open ? [] : getClubWishlists(clubId),
  ]);
  const myNominations = openDetail?.nominations.filter((n) => n.nominated_by === viewer?.id && !n.from_overlap).length ?? 0;

  return (
    <>
      <PageHeader back={{ href: `/clubs/${club.id}`, label: club.name }} title="Pick the next book" description="Nominate, rank, and let the count decide." />
      <div className="flex flex-col gap-6">
        {!openDetail ? (
          <NoRound club={club} isAdmin={isAdmin} viewerId={viewer?.id ?? null} books={books} shares={shares} />
        ) : (
          <Card>
            <CardHeader>
              <div className="flex flex-col gap-1">
                <CardTitle>{openDetail.round.title}</CardTitle>
                <p className="text-sm text-ink-muted">{STATUS_COPY[openDetail.round.status].help}</p>
              </div>
              <Badge tone="accent">{STATUS_COPY[openDetail.round.status].badge}</Badge>
            </CardHeader>
            <CardBody className="flex flex-col gap-6">
              {openDetail.round.status === "nominating" && (
                <>
                  {openDetail.nominations.length === 0 ? (
                    <EmptyState
                      title="No nominations yet"
                      action={
                        <ButtonLink href={`/clubs/${club.id}/wishlists`} size="sm" variant="secondary">
                          See what everyone wants to read
                        </ButtonLink>
                      }
                    >
                      Be the first to suggest something.
                    </EmptyState>
                  ) : (
                    <ul className="flex flex-col divide-y divide-line">
                      {openDetail.nominations.map((n) => (
                        <li key={n.id} className="flex items-center gap-3 py-3">
                          <BookCoverLink book={n.book} className="w-10" />
                          <span className="flex min-w-0 flex-1 flex-col">
                            <Link href={`/books/${n.book.id}`} className="truncate font-medium hover:text-accent">
                              {n.book.title}
                            </Link>
                            <span className="truncate text-sm text-ink-muted">
                              {n.book.authors.join(", ")} · nominated by{" "}
                              <PersonLink username={n.nominator?.username} className="tap-target">
                                {n.nominator?.display_name ?? "a member"}
                              </PersonLink>
                            </span>
                            {n.pitch && <span className="text-sm text-ink-muted italic">“{n.pitch}”</span>}
                          </span>
                          {(n.nominated_by === viewer?.id || isAdmin) && (
                            <form action={withdrawNominationAction}>
                              <input type="hidden" name="clubId" value={club.id} />
                              <input type="hidden" name="nominationId" value={n.id} />
                              <Button type="submit" size="sm" variant="ghost" edge="end">
                                {n.nominated_by === viewer?.id ? "Withdraw" : "Remove"}
                              </Button>
                            </form>
                          )}
                        </li>
                      ))}
                    </ul>
                  )}
                  <div className="flex flex-wrap items-center gap-3">
                    {myNominations < openDetail.round.nominations_per_member ? (
                      <ButtonLink href={`/books/add?club=${club.id}&round=${openDetail.round.id}`} size="sm">
                        Nominate a book
                      </ButtonLink>
                    ) : (
                      <span className="text-sm text-ink-muted">You&apos;ve used your nominations.</span>
                    )}
                    <span className="text-xs text-ink-faint">
                      {myNominations}/{openDetail.round.nominations_per_member} used
                    </span>
                  </div>
                </>
              )}

              {openDetail.round.status === "voting" && (
                <Ballot clubId={club.id} roundId={openDetail.round.id} nominations={openDetail.nominations} initial={openDetail.myBallot} />
              )}

              {isAdmin && (
                <div className="flex flex-wrap items-start gap-3 border-t border-line pt-5">
                  <AdvanceRoundButton
                    clubId={club.id}
                    roundId={openDetail.round.id}
                    label={openDetail.round.status === "nominating" ? "Open voting" : "Close and pick the winner"}
                  />
                  <form action={cancelRoundAction}>
                    <input type="hidden" name="clubId" value={club.id} />
                    <input type="hidden" name="roundId" value={openDetail.round.id} />
                    <Button type="submit" size="sm" variant="ghost">
                      Cancel round
                    </Button>
                  </form>
                </div>
              )}
            </CardBody>
          </Card>
        )}

        {lastDetail && (
          <Card>
            <CardHeader>
              <CardTitle>Last round: {lastDetail.round.title}</CardTitle>
            </CardHeader>
            <CardBody>
              {lastDetail.results.length === 0 ? <p className="text-sm text-ink-muted">No votes were cast.</p> : <Results detail={lastDetail} />}
            </CardBody>
          </Card>
        )}
      </div>
    </>
  );
}
