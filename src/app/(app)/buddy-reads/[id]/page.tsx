import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { answerBuddyReadAction, leaveBuddyReadAction } from "@/app/(app)/books/friend-note-actions";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { BuddyStandings, FriendNoteItem, InviteBuddies, ShareWithFriends, WaitingNoteRow } from "@/components/friend-notes";
import { MorphCover } from "@/components/cover-morph";
import { Button, ButtonLink } from "@/components/ui/button";
import { SectionCard } from "@/components/ui/section-card";
import { BuddySchedule } from "@/components/buddy-schedule";
import { datesLine } from "@/domain/buddy-schedule";
import { BUDDY_READ_MAX, buddySummary, isBuddyHost } from "@/domain/friend-notes";
import { getFriendsOverview, getMyProfile } from "@/lib/data";
import { getBookFriendNotes, getBuddyRead, getBuddyScheduleSource } from "@/lib/friend-notes";
import { getViewer } from "@/lib/supabase/server";
import { BackLink } from "@/components/ui/back-link";
import { BookMenu } from "@/components/book-menu";
import { localToday } from "@/domain/days";

export const metadata: Metadata = { title: "Buddy read" };

/**
 * A buddy read: one book, up to 20 friends, its dates and weekly schedule, everyone's place
 * in it side by side, and the notes they leave each other along the way (each opens when its
 * reader gets there).
 */
export default async function BuddyReadPage({ params }: PageProps<"/buddy-reads/[id]">) {
  const { id } = await params;
  const [read, viewer, me] = await Promise.all([getBuddyRead(id), getViewer(), getMyProfile()]);
  if (!read || !viewer) notFound();
  const joined = read.my_status === "joined";
  const host = isBuddyHost(read);
  const [notes, overview, source] = await Promise.all([
    getBookFriendNotes(read.book.id),
    joined ? getFriendsOverview() : null,
    host ? getBuddyScheduleSource(read.book.id) : null,
  ]);
  const dates = datesLine(read.starts_on, read.ends_on);
  const showSchedule = joined && (host || dates != null || read.weeks.length > 0);
  const filterProfanity = me?.filter_profanity ?? true;
  const memberIds = new Set(read.members.map((m) => m.id));
  const buddies = read.members.filter((m) => m.id !== viewer.id && m.status === "joined");
  // Notes between the people in this read, about this book.
  const between = (other?: { id: string } | null) => !!other && memberIds.has(other.id);
  const received = notes.received.filter((n) => n.kind === "spot" && between(n.author));
  const sent = notes.sent.filter((n) => n.kind === "spot" && between(n.recipient));
  const waiting = notes.waiting.filter((w) => memberIds.has(w.author.id));
  const myPercent = read.members.find((m) => m.id === viewer.id)?.percent ?? null;
  const invitable = (overview?.friends ?? []).filter((f) => !memberIds.has(f.id)).map(({ id: fid, username, display_name, avatar_url }) => ({ id: fid, username, display_name, avatar_url }));

  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-5">
      <CoverBackdrop book={read.book} />
      <BackLink href="/friends" label="Friends" />
      <header className="flex items-center gap-4">
        <BookMenu bookId={read.book.id} title={read.book.title} compact className="shrink-0">
          <Link href={`/books/${read.book.id}`} className="block">
            <MorphCover bookId={read.book.id} title={read.book.title} authors={read.book.authors} src={read.book.cover_url} className="w-20" />
          </Link>
        </BookMenu>
        <div className="flex min-w-0 flex-col gap-1">
          <p className="text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">Buddy read</p>
          <h1 className="font-display text-2xl leading-tight font-semibold tracking-tight text-ink">
            <Link href={`/books/${read.book.id}`} className="hover:underline">
              {read.book.title}
            </Link>
          </h1>
          <p className="text-sm text-ink-muted">{buddySummary(read, viewer.id)}</p>
          {dates && <p className="text-sm text-ink-muted">{dates}</p>}
        </div>
      </header>

      {!joined && (
        <SectionCard title="You're invited">
          <p className="text-sm text-ink-muted">
            Join to read {read.book.title} together. Everyone who joins sees each other&apos;s progress in this one book, whatever their privacy setting, and once you
            both finish, each other&apos;s rating. You can leave each other notes that open when you get there.
          </p>
          <div className="flex flex-wrap gap-2">
            <form action={answerBuddyReadAction}>
              <input type="hidden" name="id" value={read.id} />
              <input type="hidden" name="join" value="true" />
              <Button type="submit">Join</Button>
            </form>
            <form action={answerBuddyReadAction}>
              <input type="hidden" name="id" value={read.id} />
              <input type="hidden" name="join" value="false" />
              <Button type="submit" variant="secondary">
                Decline
              </Button>
            </form>
          </div>
        </SectionCard>
      )}

      {showSchedule && (
        <SectionCard id="schedule" title="Schedule">
          <BuddySchedule read={read} viewerId={viewer.id} chapters={source?.chapters ?? []} pageCount={source?.pageCount ?? null} today={localToday()} />
        </SectionCard>
      )}

      <SectionCard
        title="Where everyone is"
        aside={
          joined ? (
            <ButtonLink href={`/books/${read.book.id}`} size="sm" variant="secondary">
              Log progress
            </ButtonLink>
          ) : undefined
        }
      >
        <BuddyStandings read={read} viewerId={viewer.id} />
        {joined && myPercent == null && <p className="text-xs text-ink-faint">Add the book to your library and log your reading to show up here.</p>}
      </SectionCard>

      {joined && (
        <SectionCard id="notes" title="Notes along the way">
          {received.length + sent.length + waiting.length === 0 ? (
            <p className="text-sm text-ink-muted">Leave your buddies a note at the spot you&apos;re at. Each of them sees it when their own reading gets there.</p>
          ) : (
            <ul className="flex flex-col divide-y divide-line">
              {waiting.map((w) => (
                <WaitingNoteRow key={w.id} note={w} />
              ))}
              {received.map((n) => (
                <FriendNoteItem key={n.id} note={n} viewerId={viewer.id} filterProfanity={filterProfanity} />
              ))}
              {sent.map((n) => (
                <FriendNoteItem key={n.id} note={n} viewerId={viewer.id} filterProfanity={filterProfanity} />
              ))}
            </ul>
          )}
        </SectionCard>
      )}

      {joined && buddies.length > 0 && (
        <section aria-labelledby="leave-note-title" className="flex flex-col gap-3">
          <h2 id="leave-note-title" className="font-display text-lg font-semibold tracking-tight text-ink">
            Leave a note
          </h2>
          <ShareWithFriends bookId={read.book.id} friends={buddies} startPercent={myPercent} initialMode="spot" onlySpot />
        </section>
      )}

      {joined && (
        <SectionCard title="Invite more friends">
          {read.members.length >= BUDDY_READ_MAX ? (
            <p className="text-sm text-ink-muted">
              This buddy read is full ({BUDDY_READ_MAX} readers). For a bigger group,{" "}
              <Link href="/clubs/new" className="font-medium text-ink underline-offset-2 hover:underline">
                start a club
              </Link>
              .
            </p>
          ) : invitable.length === 0 ? (
            <p className="text-sm text-ink-muted">All your friends are already here.</p>
          ) : (
            <InviteBuddies id={read.id} friends={invitable} room={BUDDY_READ_MAX - read.members.length} />
          )}
        </SectionCard>
      )}

      {joined && (
        <form action={leaveBuddyReadAction} className="flex justify-center pb-4">
          <input type="hidden" name="id" value={read.id} />
          <Button type="submit" variant="ghost" size="sm">
            Leave this buddy read
          </Button>
        </form>
      )}
    </div>
  );
}
