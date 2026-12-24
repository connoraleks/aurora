import { Fragment } from "react";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { BookCoverLink } from "@/components/book-links";
import { PersonLink } from "@/components/person-link";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { getClub, getClubWishlists, getMyCollections, getMyShelf, getRounds, getWishlistOverlap } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { stopSharingWishlistAction } from "./actions";
import { BringWishlistForm, NominateOverlapButton, NominateTopForm } from "./wishlist-forms";

export const metadata: Metadata = { title: "Wishlist overlap" };

export default async function WishlistsPage({ params }: PageProps<"/clubs/[clubId]/wishlists">) {
  const { clubId } = await params;
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, viewer] = await Promise.all([getClub(clubId), getViewer()]);
  if (!club || !viewer) notFound();
  const [shares, overlaps, rounds, shelf, collections] = await Promise.all([
    getClubWishlists(clubId),
    getWishlistOverlap(clubId),
    getRounds(clubId),
    getMyShelf(),
    getMyCollections(),
  ]);
  const isAdmin = club.myRole !== "member";
  const openRound = rounds.find((r) => r.status !== "closed");
  const mine = shares.find((s) => s.user_id === viewer.id);
  const member = (id: string) => club.members.find((m) => m.user_id === id);
  const nameOf = (id: string) => member(id)?.profile?.display_name ?? "Member";
  // Shares from people who left don't count.
  const sharers = shares.filter((s) => member(s.user_id));
  const unfinished = new Set(shelf.filter((e) => e.status !== "finished").map((e) => e.id));
  const wantCount = shelf.filter((e) => e.status === "want_to_read").length;
  const shelves = collections.map((c) => ({ id: c.id, name: c.name, count: c.entryIds.filter((id) => unfinished.has(id)).length }));
  const myListName = mine ? (mine.collection_id ? (collections.find((c) => c.id === mine.collection_id)?.name ?? "A shelf") : "Want to read") : null;
  const available = overlaps.filter((o) => !o.in_club && !o.nominated).length;

  return (
    <>
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title="Wishlist overlap"
        description="Everyone who's interested brings a wishlist. Books that show up on more than one rise to the top."
      />
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[2fr_1fr]">
        <Card>
          <CardHeader>
            <CardTitle>Wanted by more than one of you</CardTitle>
            <span className="text-sm text-ink-faint">{overlaps.length}</span>
          </CardHeader>
          <CardBody className="flex flex-col gap-5">
            {isAdmin && available > 0 && (!openRound || openRound.status === "nominating") && (
              <NominateTopForm clubId={club.id} hasOpenRound={!!openRound} available={available} />
            )}
            {overlaps.length === 0 ? (
              <EmptyState title={sharers.length < 2 ? "Waiting on wishlists" : "No overlap yet"}>
                {sharers.length < 2
                  ? "Once two or more members bring a wishlist, the books you have in common show up here."
                  : "Nothing is on two lists yet. Add more to your Want to read, or bring a different shelf."}
              </EmptyState>
            ) : (
              <ol className="flex flex-col divide-y divide-line">
                {overlaps.map((o, i) => (
                  <li key={o.match_key} className="flex items-center gap-3 py-3">
                    <span className="w-5 text-sm text-ink-faint tabular-nums">{i + 1}</span>
                    <BookCoverLink book={{ id: o.book_id, title: o.title, authors: o.authors, cover_url: o.cover_url }} className="w-10" />
                    <span className="flex min-w-0 flex-1 flex-col gap-1">
                      <Link href={`/books/${o.book_id}`} className="truncate font-medium hover:text-accent">
                        {o.title}
                      </Link>
                      <span className="truncate text-sm text-ink-muted">{o.authors.join(", ")}</span>
                      <span className="flex flex-wrap items-center gap-2">
                        <span className="flex -space-x-1.5">
                          {o.wanted_by.slice(0, 6).map((id) => (
                            <Avatar key={id} name={nameOf(id)} src={member(id)?.profile?.avatar_url} size="sm" className="ring-2 ring-surface" />
                          ))}
                        </span>
                        <span className="text-xs text-ink-faint">
                          {o.wanted_count} of {sharers.length} ·{" "}
                          {o.wanted_by.map((id, j) => (
                            <Fragment key={id}>
                              {j > 0 && ", "}
                              <PersonLink username={member(id)?.profile?.username} className="tap-target">
                                {nameOf(id)}
                              </PersonLink>
                            </Fragment>
                          ))}
                        </span>
                      </span>
                    </span>
                    <span className="flex shrink-0 flex-col items-end gap-1">
                      {o.in_club ? (
                        <Badge>Club book</Badge>
                      ) : o.nominated ? (
                        <Badge tone="accent">Nominated</Badge>
                      ) : openRound?.status === "nominating" ? (
                        <NominateOverlapButton clubId={club.id} roundId={openRound.id} bookId={o.book_id} count={o.wanted_count} />
                      ) : null}
                    </span>
                  </li>
                ))}
              </ol>
            )}
            {openRound && (
              <ButtonLink href={`/clubs/${club.id}/vote`} size="sm" variant="ghost" edge="start" className="self-start">
                {openRound.status === "voting" ? "Voting is open: rank the books" : `${openRound.title}: see nominations`}
              </ButtonLink>
            )}
          </CardBody>
        </Card>

        <div className="flex flex-col gap-6">
          <Card>
            <CardHeader>
              <CardTitle>Your wishlist</CardTitle>
            </CardHeader>
            <CardBody className="flex flex-col gap-4">
              <p className="text-sm text-ink-muted">
                {mine
                  ? `You're bringing ${myListName}.`
                  : "Pick a list to bring. The club only sees books that are on someone else's list too, never your whole list."}
              </p>
              <BringWishlistForm
                clubId={club.id}
                shelves={shelves}
                current={mine ? (mine.collection_id ?? "want") : null}
                wantCount={wantCount}
              />
              {mine && (
                <form action={stopSharingWishlistAction}>
                  <input type="hidden" name="clubId" value={club.id} />
                  <Button type="submit" size="sm" variant="ghost" edge="start">
                    Stop bringing it
                  </Button>
                </form>
              )}
            </CardBody>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle>Who&apos;s in</CardTitle>
              <span className="text-sm text-ink-faint">
                {sharers.length} of {club.members.length}
              </span>
            </CardHeader>
            <CardBody>
              {sharers.length === 0 ? (
                <p className="text-sm text-ink-muted">Nobody has brought a list yet.</p>
              ) : (
                <ul className="flex flex-col gap-3">
                  {sharers.map((s) => (
                    <li key={s.user_id} className="flex items-center gap-3">
                      <PersonLink username={member(s.user_id)?.profile?.username} className="flex min-w-0 items-center gap-3">
                        <Avatar name={nameOf(s.user_id)} src={member(s.user_id)?.profile?.avatar_url} size="sm" />
                        <span className="truncate text-sm font-medium">{nameOf(s.user_id)}</span>
                      </PersonLink>
                    </li>
                  ))}
                </ul>
              )}
            </CardBody>
          </Card>
        </div>
      </div>
    </>
  );
}
