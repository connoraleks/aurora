"use client";

import { useActionState } from "react";
import { VoteCount } from "@/components/pick-vote";
import { Alert } from "@/components/ui/alert";
import { BookCover } from "@/components/ui/book-cover";
import { buttonClasses } from "@/components/ui/button";
import { PendingButton } from "@/components/ui/pending-button";
import { pickVoteLeaders, showsCounts, type PickVote } from "@/domain/pick-vote";
import { cn } from "@/lib/cn";
import { castPickVoteAction, type CastState } from "./actions";

/**
 * The books side by side, each with its own vote button. The count shows once you've voted (or
 * it's over, or it's yours), so nobody is swayed by who's ahead.
 */
export function PickVoteBallot({ vote }: { vote: PickVote }) {
  const [state, action] = useActionState<CastState, FormData>(castPickVoteAction, {});
  const counted = showsCounts(vote);
  const canVote = !vote.closed && !vote.mine;
  const leaders = vote.closed ? pickVoteLeaders(vote.books) : [];
  return (
    <form action={action} className="flex flex-col gap-5">
      <input type="hidden" name="code" value={vote.code} />
      <ul className={cn("grid grid-cols-2 gap-x-4 gap-y-8 sm:gap-x-6", vote.books.length === 3 && "sm:grid-cols-3", vote.books.length === 4 && "sm:grid-cols-4", vote.books.length === 2 && "max-w-md")}>
        {vote.books.map((book) => {
          const mine = vote.votedFor === book.id;
          return (
            <li key={book.id} className="flex min-w-0 flex-col gap-3">
              <div className={cn("rounded-[6px]", mine && "outline-3 outline-offset-4 outline-accent", leaders.length > 0 && !leaders.includes(book) && "opacity-60")}>
                <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-full" priority />
              </div>
              <div className="flex min-w-0 flex-1 flex-col gap-1">
                <h2 className="line-clamp-3 font-display text-lg leading-tight font-semibold text-ink">{book.title}</h2>
                {book.authors[0] && <p className="truncate text-sm text-ink-muted">{book.authors[0]}</p>}
                {counted && book.votes != null && <VoteCount votes={book.votes} total={vote.total} title={book.title} />}
              </div>
              {canVote &&
                (mine ? (
                  <p className="flex h-11 items-center justify-center rounded-full bg-accent-soft px-4 text-sm font-semibold text-ink">Your vote</p>
                ) : (
                  <PendingButton
                    type="submit"
                    name="book"
                    value={book.id}
                    aria-label={`${vote.votedFor ? "Switch to" : "Vote for"} ${book.title}`}
                    className={buttonClasses({ variant: vote.votedFor ? "secondary" : "primary", className: "h-11 w-full px-3" })}
                  >
                    {vote.votedFor ? "Switch" : "Vote"}
                  </PendingButton>
                ))}
            </li>
          );
        })}
      </ul>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
    </form>
  );
}
