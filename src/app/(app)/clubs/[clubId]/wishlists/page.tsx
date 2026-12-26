import { Fragment, Suspense } from "react";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { BookCoverLink } from "@/components/book-links";
import { PersonLink } from "@/components/person-link";
import { SuggestionRowView } from "@/components/suggestion-card";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { listPrivacy } from "@/domain/club-wishlists";
import { loadClubWishlistRows } from "@/lib/club-wishlists";
import { cn } from "@/lib/cn";
import {
  getClub,
  getClubWishlists,
  getMyCollections,
  getMySettings,
  getMyShelf,
  getRounds,
  getWishlistOverlap,
} from "@/lib/data";
import { loadOpenRounds, quietly } from "@/lib/discovery";
import { createClient, getViewer } from "@/lib/supabase/server";
import { stopSharingWishlistAction } from "./actions";
import { BringWishlistForm, NominateOverlapButton, NominateTopForm } from "./wishlist-forms";

export const metadata: Metadata = { title: "Club wishlists" };

/**
 * A club's Wishlists: the books on more than one list, then the ones that suit you, then what
 * each member wants to read. The iPhone app's ClubWishlistsView matches.
 */

export default async function WishlistsPage({ params }: PageProps<"/clubs/[clubId]/wishlists">) {
  const { clubId } = await params;
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, viewer] = await Promise.all([getClub(clubId), getViewer()]);
  if (!club || !viewer) notFound();
  const [shares, overlaps, rounds, shelf, collections, settings] = await Promise.all([
    getClubWishlists(clubId),
    getWishlistOverlap(clubId),
    getRounds(clubId),
    getMyShelf(),
    getMyCollections(),
    getMySettings(),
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
  const shelves = collections.map((c) => ({
    id: c.id,
    name: c.name,
    count: c.entryIds.filter((id) => unfinished.has(id)).length,
  }));
  const myListName = mine
    ? mine.collection_id
      ? (collections.find((c) => c.id === mine.collection_id)?.name ?? "A shelf")
      : "Want to read"
    : null;
  const available = overlaps.filter((o) => !o.in_club && !o.nominated).length;

  return (
    <>
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title="Club wishlists"
        description="Bring a list, find the books you share, and see what everyone else wants to read."
      />
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[2fr_1fr]">
        <div className="flex min-w-0 flex-col gap-10">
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
                <p className="text-sm text-ink-muted">
                  {sharers.length < 2
                    ? "Once two or more of you bring a list, the books you have in common show up here."
                    : mine
                      ? "No book is on two lists yet. Tap + on one below and it moves up here."
                      : "No book is on two lists yet. Bring yours to see what you share."}
                </p>
              ) : (
                <ol className="flex flex-col divide-y divide-line">
                  {overlaps.map((o, i) => (
                    <li key={o.match_key} className="flex items-center gap-3 py-3">
                      <span className="w-5 text-sm text-ink-faint tabular-nums">{i + 1}</span>
                      <BookCoverLink
                        book={{ id: o.book_id, title: o.title, authors: o.authors, cover_url: o.cover_url }}
                        className="w-10"
                      />
                      <span className="flex min-w-0 flex-1 flex-col gap-1">
                        <Link href={`/books/${o.book_id}`} className="truncate font-medium hover:text-accent">
                          {o.title}
                        </Link>
                        <span className="truncate text-sm text-ink-muted">{o.authors.join(", ")}</span>
                        <span className="flex flex-wrap items-center gap-2">
                          <span className="flex -space-x-1.5">
                            {o.wanted_by.slice(0, 6).map((id) => (
                              <Avatar
                                key={id}
                                name={nameOf(id)}
                                src={member(id)?.profile?.avatar_url}
                                size="sm"
                                className="ring-2 ring-surface"
                              />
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
                          <NominateOverlapButton
                            clubId={club.id}
                            roundId={openRound.id}
                            bookId={o.book_id}
                            count={o.wanted_count}
                          />
                        ) : null}
                      </span>
                    </li>
                  ))}
                </ol>
              )}
              {openRound && (
                <ButtonLink
                  href={`/clubs/${club.id}/vote`}
                  size="sm"
                  variant="ghost"
                  edge="start"
                  className="self-start"
                >
                  {openRound.status === "voting"
                    ? "Voting is open: rank the books"
                    : `${openRound.title}: see nominations`}
                </ButtonLink>
              )}
            </CardBody>
          </Card>
          {sharers.some((s) => s.user_id !== viewer.id) && (
            <Suspense fallback={<p className="text-sm text-ink-faint">Finding books you might like…</p>}>
              <WishlistRows clubId={club.id} viewerId={viewer.id} />
            </Suspense>
          )}
        </div>

        {/* Until you've brought a list, that's the first thing to do here. */}
        <div className={cn("flex flex-col gap-6", !mine && "order-first lg:order-none")}>
          <Card>
            <CardHeader>
              <CardTitle>Your wishlist</CardTitle>
            </CardHeader>
            <CardBody className="flex flex-col gap-4">
              <p className="text-sm text-ink-muted">
                {mine ? `You're bringing ${myListName}.` : "Pick a list to bring."}{" "}
                {listPrivacy(settings.shelf_visibility)}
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
                      <PersonLink
                        username={member(s.user_id)?.profile?.username}
                        className="flex min-w-0 items-center gap-3"
                      >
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

/** Under the overlaps: what suits you from the others' lists, then each member's. */
async function WishlistRows({ clubId, viewerId }: { clubId: string; viewerId: string }) {
  const supabase = await createClient();
  const [{ rows, note }, rounds] = await Promise.all([
    // The overlaps above still help when this can't load.
    quietly(
      loadClubWishlistRows(supabase, viewerId, clubId),
      { rows: [], note: "Couldn't load what the others want to read. Try again in a moment." },
      "club wishlists",
    ),
    loadOpenRounds(supabase),
  ]);
  const here = rounds.filter((r) => r.clubId === clubId);
  return (
    <>
      {rows.map((row) => (
        <SuggestionRowView key={row.title} row={row} rounds={here} />
      ))}
      {note && <p className="text-sm text-ink-muted">{note}</p>}
    </>
  );
}
