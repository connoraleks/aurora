import Link from "next/link";
import { answerBuddyReadAction } from "@/app/(app)/books/friend-note-actions";
import { FriendNoteItem, RecommendationCard, WaitingNoteRow } from "@/components/friend-notes";
import { BookCover } from "@/components/ui/book-cover";
import { Button, ButtonLink } from "@/components/ui/button";
import { MORE_ICON, MoreRow } from "@/app/(app)/books/[bookId]/more-list";
import { localToday } from "@/domain/buddy-schedule";
import { buddySummary, buddyWeekLine, friendsRowValue, type BuddyRead } from "@/domain/friend-notes";
import type { BookFriendNotes, FriendInbox } from "@/lib/friend-notes";
import { percentText } from "@/domain/progress";
import { cn } from "@/lib/cn";

/**
 * One buddy read as a row: the book, who it's with, and Join / Open, which go under the title when
 * there's little room beside it (as in `PersonRow`).
 */
export function BuddyReadRow({ read, viewerId, showBook = true }: { read: BuddyRead; viewerId: string; showBook?: boolean }) {
  const me = read.members.find((m) => m.id === viewerId);
  const week = read.my_status === "joined" ? buddyWeekLine(read, localToday()) : null;
  return (
    <li className={cn("flex flex-wrap items-center gap-x-3 gap-y-2 py-3", showBook && "pl-13")}>
      {showBook && (
        <Link href={`/buddy-reads/${read.id}`} className="-ml-13 shrink-0" tabIndex={-1} aria-hidden>
          <BookCover title={read.book.title} authors={read.book.authors} src={read.book.cover_url} className="w-10" />
        </Link>
      )}
      <Link href={`/buddy-reads/${read.id}`} className="flex min-w-0 flex-1 basis-36 flex-col hover:text-accent">
        <span className={showBook ? "line-clamp-2 text-sm font-semibold text-ink" : "truncate text-sm font-semibold text-ink"}>{showBook ? read.book.title : "Buddy read"}</span>
        <span className={showBook ? "line-clamp-2 text-xs text-ink-muted" : "truncate text-xs text-ink-muted"}>
          {/* Among other things in "For you", say what this row is. */}
          {showBook && "Buddy read · "}
          {buddySummary(read, viewerId)}
          {read.my_status === "joined" && me?.percent != null ? ` · you're at ${percentText(me.percent)}` : ""}
          {week ? ` · ${week}` : ""}
        </span>
      </Link>
      {read.my_status === "invited" ? (
        <span className="flex shrink-0 gap-1">
          <form action={answerBuddyReadAction}>
            <input type="hidden" name="id" value={read.id} />
            <input type="hidden" name="join" value="true" />
            <Button type="submit" size="sm">
              Join
            </Button>
          </form>
          <form action={answerBuddyReadAction}>
            <input type="hidden" name="id" value={read.id} />
            <input type="hidden" name="join" value="false" />
            <Button type="submit" size="sm" variant="ghost" edge="end">
              Decline
            </Button>
          </form>
        </span>
      ) : (
        <ButtonLink href={`/buddy-reads/${read.id}`} size="sm" variant="secondary">
          Open
        </ButtonLink>
      )}
    </li>
  );
}

/**
 * A book's "Friends" row in More: buddy reads of it, what friends sent you about it (notes
 * past your place stay locked), and what you sent. Always offers "Share with friends".
 */
export function BookFriendsRow({ bookId, notes, viewerId, filterProfanity }: { bookId: string; notes: BookFriendNotes; viewerId: string; filterProfanity: boolean }) {
  const empty = notes.received.length + notes.sent.length + notes.waiting.length + notes.buddyReads.length === 0;
  return (
    <MoreRow id="friends" icon={MORE_ICON.friends} label="Friends" value={friendsRowValue(notes)}>
      {empty ? (
        <p className="text-sm text-ink-muted">Recommend this to a friend, leave them a note that waits at a spot in the book, or read it together.</p>
      ) : (
        <ul className="flex flex-col divide-y divide-line">
          {notes.buddyReads.map((r) => (
            <BuddyReadRow key={r.id} read={r} viewerId={viewerId} showBook={false} />
          ))}
          {notes.waiting.map((w) => (
            <WaitingNoteRow key={w.id} note={w} />
          ))}
          {notes.received.map((n) => (
            <FriendNoteItem key={n.id} note={n} viewerId={viewerId} filterProfanity={filterProfanity} />
          ))}
          {notes.sent.map((n) => (
            <FriendNoteItem key={n.id} note={n} viewerId={viewerId} filterProfanity={filterProfanity} />
          ))}
        </ul>
      )}
      <div>
        <ButtonLink href={`/books/${bookId}/share`} size="sm" variant="secondary">
          Share with friends
        </ButtonLink>
      </div>
    </MoreRow>
  );
}

/**
 * What waits for you on Friends, as the groups of one "For you" card: buddy reads, books
 * friends recommended, and notes waiting or just reached. Each keeps its own id, so links
 * from notifications still land on the right rows.
 */
export function FriendInboxLists({ inbox, viewerId, filterProfanity }: { inbox: FriendInbox; viewerId: string; filterProfanity: boolean }) {
  const notes = inbox.waiting.length + inbox.reached.length;
  return (
    <>
      {inbox.buddyReads.length > 0 && (
        <ul id="buddy-reads" className="flex scroll-mt-24 flex-col divide-y divide-line">
          {inbox.buddyReads.map((r) => (
            <BuddyReadRow key={r.id} read={r} viewerId={viewerId} />
          ))}
        </ul>
      )}
      {inbox.recommendations.length > 0 && (
        <ul id="recommended" className="flex scroll-mt-24 flex-col divide-y divide-line">
          {inbox.recommendations.map((n) => (
            <RecommendationCard key={n.id} note={n} filterProfanity={filterProfanity} />
          ))}
        </ul>
      )}
      {notes > 0 && (
        <ul id="notes" className="flex scroll-mt-24 flex-col divide-y divide-line">
          {inbox.reached.map((n) => (
            <FriendNoteItem key={n.id} note={n} viewerId={viewerId} filterProfanity={filterProfanity} showBook />
          ))}
          {inbox.waiting.map((w) => (
            <WaitingNoteRow key={w.id} note={w} showBook />
          ))}
        </ul>
      )}
    </>
  );
}
