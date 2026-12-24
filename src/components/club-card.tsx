import Link from "next/link";
import { ClubEmblem } from "@/components/club-look";
import { ClubMenu } from "@/components/club-menu";
import { Badge } from "@/components/ui/badge";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { ProgressBar } from "@/components/ui/progress";
import type { ClubLook } from "@/domain/club-look";
import { type ClubCard, clubProgressLabel, myProgressLabel, newCommentsLabel, roundAction, roundLine } from "@/domain/club-cards";
import { formatMeetingTime } from "@/domain/meetings";

interface Club {
  id: string;
  name: string;
  role: "owner" | "admin" | "member";
  member_count: number;
}

const members = (n: number) => `${n} ${n === 1 ? "member" : "members"}`;

interface ClubCardProps {
  club: Club;
  card: ClubCard | undefined;
  look?: ClubLook;
  timeZone?: string;
}

/**
 * One club, with what it is reading, where you and the club are, and what's new. Holding it (or
 * a right-click) offers the club, its book and the rest. The menu goes around the glass, not in
 * it: a blurred panel would hold a floating menu inside its own edges.
 */
export function ClubCardView(props: ClubCardProps) {
  const { club, card } = props;
  return (
    <ClubMenu club={{ id: club.id, name: club.name, canInvite: club.role !== "member" }} card={card}>
      <ClubPanel {...props} />
    </ClubMenu>
  );
}

function ClubPanel({ club, card, look, timeZone }: ClubCardProps) {
  const meeting = card?.meeting ? `Next meeting ${formatMeetingTime(card.meeting.startsAt, timeZone ?? card.meeting.timeZone, { withZone: true })}` : "No meeting scheduled";
  // The whole card opens the club; the buttons sit above that link.
  const name = (
    <span className="flex items-start justify-between gap-2">
      <span className="flex min-w-0 items-center gap-2">
        {/* The club's emblem, small: the name beside it says whose it is. */}
        {look?.emblem && <ClubEmblem look={look} size={28} decorative />}
        <Link
          href={`/clubs/${club.id}`}
          className="font-display text-lg leading-snug font-semibold after:absolute after:inset-0 after:rounded-2xl hover:text-accent"
        >
          {club.name}
        </Link>
      </span>
      {club.role !== "member" && <Badge tone="accent">{club.role}</Badge>}
    </span>
  );
  const shell = "glass relative flex h-full flex-col gap-4 rounded-2xl p-card transition-colors hover:border-line-strong";

  if (!card?.clubBookId || !card.bookTitle) {
    return (
      <article className={shell}>
        <div className="flex flex-col gap-1.5">
          <p className="text-xs font-semibold tracking-[0.12em] text-ink-faint uppercase">No book yet</p>
          {name}
          <p className="text-sm text-ink-muted">{card?.round ? roundLine(card.round) : `Nothing picked yet. ${members(club.member_count)}.`}</p>
          <p className="text-sm text-ink-muted">{meeting}</p>
        </div>
        {card?.round && (
          <div className="mt-auto flex justify-end">
            <ButtonLink href={`/clubs/${club.id}/vote`} size="sm" className="z-10">
              {roundAction(card.round)}
            </ButtonLink>
          </div>
        )}
      </article>
    );
  }

  const average = clubProgressLabel(card.averagePercent, card.readers);
  return (
    <article className={shell}>
      <div className="flex gap-4">
        <BookCover title={card.bookTitle} authors={card.bookAuthors} src={card.coverUrl} className="w-14 shrink-0 self-start" />
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          {name}
          <p className="line-clamp-2 text-sm text-ink-muted">Reading {card.bookTitle}</p>
          <p className="text-sm text-ink-muted">{meeting}</p>
        </div>
      </div>
      <div className="flex flex-col gap-2">
        <div className="flex items-baseline justify-between gap-3 text-sm">
          <span className="font-medium">{myProgressLabel(card.myPercent)}</span>
          {average && <span className="text-ink-muted">{average}</span>}
        </div>
        <ProgressBar value={card.myPercent ?? 0} label="Your progress" />
      </div>
      <div className="mt-auto flex items-center justify-between gap-3">
        {card.newComments > 0 ? (
          <span className="flex items-center gap-2 text-sm font-semibold text-accent">
            <span aria-hidden className="size-2 rounded-full bg-accent" />
            {newCommentsLabel(card.newComments)}
          </span>
        ) : (
          <span className="text-sm text-ink-muted">{newCommentsLabel(0)}</span>
        )}
        <ButtonLink href={`/clubs/${club.id}/books/${card.clubBookId}`} size="sm" variant="secondary" className="z-10">
          Discussion
        </ButtonLink>
      </div>
    </article>
  );
}
