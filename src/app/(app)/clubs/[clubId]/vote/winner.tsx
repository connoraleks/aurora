import Link from "next/link";
import type { ReactNode } from "react";
import { BookCoverLink } from "@/components/book-links";
import { StartClubBook } from "@/components/start-club-book";
import { ButtonLink } from "@/components/ui/button";
import { winnerTitle } from "@/domain/book-vote";
import { finishedCount, startedLine, startsWhen } from "@/domain/club-books";
import { dayKey } from "@/domain/days";
import { cn } from "@/lib/cn";
import type { ClubDetail, MemberProgress, NominationRow } from "@/lib/data";

/** What the Winner step needs to know about the club's reading. */
export interface ClubReading {
  viewerId: string | null;
  /** Everyone's place in the book being read, as far as you may see it. */
  progress: MemberProgress[];
  timeZone: string;
}

/**
 * The Winner step while it's news: the book, and the way on to it. It waits in Up next until an
 * admin starts it from here, since the club may still be reading another. `children` is how the
 * vote went.
 */
export function Winner({
  club,
  book,
  picked,
  ballots,
  reading: { viewerId, progress, timeZone },
  children,
}: {
  club: ClubDetail;
  book: NominationRow["book"];
  picked: string;
  ballots: number;
  reading: ClubReading;
  children: ReactNode;
}) {
  const today = dayKey(new Date(), timeZone);
  const mine = club.currentBooks.find((cb) => cb.book_id === book.id);
  const current = club.currentBooks.find((cb) => cb.status === "current");
  const isAdmin = club.myRole !== "member";
  const done = progress.filter((p) => p.status === "finished").length;
  const count = finishedCount(done, club.members.length);
  const reads = mine?.status === "current";
  const words = reads && startedLine({ startedAt: mine.started_at, finishBy: mine.finish_by, today, timeZone });
  return (
    <div className="flex flex-col gap-6 px-card py-card">
      <div className="flex flex-col items-center gap-5 pt-1 text-center">
        <div className="flex flex-col gap-1">
          <h2 className="font-display text-2xl font-semibold tracking-tight text-balance text-ink">{winnerTitle(book.title, { ballots, place: mine?.status })}</h2>
          <p className="text-sm text-ink-muted">{words || picked}</p>
        </div>
        <span className="relative">
          <span aria-hidden className="absolute -inset-3 rounded-full bg-accent/35 blur-2xl" />
          <BookCoverLink book={book} className="relative w-36" />
        </span>
      </div>

      {reads && (
        <div className="flex flex-wrap justify-center gap-2">
          <ButtonLink href={`/books/${book.id}#log`}>{progress.some((p) => p.user_id === viewerId) ? "Log progress" : "Start reading"}</ButtonLink>
          <ButtonLink href={`/clubs/${club.id}/books/${mine.id}`} variant="secondary">
            Discussion
          </ButtonLink>
        </div>
      )}

      {mine?.status === "upcoming" &&
        (isAdmin ? (
          <StartClubBook
            look="big"
            clubId={club.id}
            clubBookId={mine.id}
            title={book.title}
            finishBy={mine.finish_by}
            current={current?.book.title ?? null}
            today={today}
          >
            {current && (
              <>
                <div className="flex items-center gap-3">
                  <BookCoverLink book={current.book} className="w-10" />
                  <Link href={`/clubs/${club.id}/books`} className="flex min-w-0 flex-1 flex-col hover:text-accent">
                    <span className="font-medium">You&apos;re still reading {current.book.title}</span>
                    <span className="text-sm text-ink-muted">{count}</span>
                  </Link>
                </div>
                <Finished done={done} members={club.members.length} />
              </>
            )}
          </StartClubBook>
        ) : (
          <div className="flex flex-col items-start gap-4 rounded-xl border border-line bg-surface-sunken p-4">
            <div className="flex flex-col gap-1">
              <p className="font-medium">It&apos;s up next</p>
              <p className="text-sm text-ink-muted">{startsWhen(current?.book.title ?? null, count)}</p>
            </div>
            {current && <Finished done={done} members={club.members.length} />}
            <ButtonLink href={`/books/${book.id}#copy`} variant="secondary" size="sm">
              Get a copy
            </ButtonLink>
          </div>
        ))}

      {children && (
        <div className="flex flex-col gap-4 border-t border-line pt-5">
          <h3 className="text-sm font-semibold text-ink-muted">How the vote went</h3>
          {children}
        </div>
      )}
    </div>
  );
}

/** A piece for each member, lit for each who has finished. The words beside it say the same, and stand alone in a big club. */
function Finished({ done, members }: { done: number; members: number }) {
  if (members > 24) return null;
  return (
    <span aria-hidden className="flex w-full gap-1.5">
      {Array.from({ length: members }, (_, i) => (
        <span key={i} className={cn("h-1.5 flex-1 rounded-full", i < done ? "bg-success" : "bg-ink/10")} />
      ))}
    </span>
  );
}
