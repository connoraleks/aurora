import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { VoteCount } from "@/components/pick-vote";
import { ShareLinkButton } from "@/components/share-link-button";
import { SharePictureButton } from "@/components/share-picture";
import { AskFirstButton } from "@/components/ui/ask-first";
import { BookCover } from "@/components/ui/book-cover";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { SectionCard } from "@/components/ui/section-card";
import {
  PICK_VOTE_INVITE,
  PICK_VOTE_PICTURE,
  PICK_VOTE_TITLE,
  pickVoteAddress,
  pickVoteCard,
  pickVoteHeading,
  pickVotePath,
  pickVoteResult,
  pickVoteTimeLeft,
  type PickVote,
} from "@/domain/pick-vote";
import { shareCardFileName } from "@/domain/share-card";
import { loadMyPickVote, loadPickableBooks } from "@/lib/pick-vote";
import { createClient, getViewer } from "@/lib/supabase/server";
import { closePickVoteAction, deletePickVoteAction } from "./actions";
import { AskForm } from "./ask-form";

export const metadata: Metadata = { title: PICK_VOTE_TITLE };

/** "Help me pick": put books up for a vote, send the link, see how it's going. */
export default async function AskPage() {
  const [viewer, supabase] = await Promise.all([getViewer(), createClient()]);
  if (!viewer) redirect("/sign-in");
  const { ready, vote } = await loadMyPickVote(supabase);
  const open = vote != null && !vote.closed;
  // One vote at a time: the form waits until this one is over.
  const library = ready && !open ? await loadPickableBooks(supabase, viewer.id) : [];
  return (
    <>
      <PageHeader back={{ href: "/shelf/discover", label: "Discover" }} title={PICK_VOTE_TITLE} description={open ? undefined : PICK_VOTE_INVITE} />
      {!ready ? (
        <EmptyState title="Votes aren't available right now">Try again in a few minutes.</EmptyState>
      ) : (
        <div className="flex flex-col gap-10">
          {vote && <Standing vote={vote} />}
          {!open && (
            <section aria-label={vote ? "Ask again" : "Ask friends"} className="flex flex-col gap-4">
              {vote && <h2 className="font-display text-2xl font-semibold tracking-tight">Ask again</h2>}
              <AskForm library={library} />
            </section>
          )}
        </div>
      )}
    </>
  );
}

/** Your vote: the link to send while it's open, and the count so far or for good. */
function Standing({ vote }: { vote: PickVote }) {
  const path = pickVotePath(vote.code);
  return (
    <SectionCard title={vote.closed ? "Your last vote" : "Your vote is open"} aside={<span className="text-sm text-ink-muted">{pickVoteTimeLeft(vote.closesAt)}</span>} className="max-w-2xl gap-5">
      <p className="text-ink">{pickVoteResult(vote)}</p>
      <ul className="flex flex-col gap-4">
        {vote.books.map((book) => (
          <li key={book.id} className="flex items-center gap-4">
            <Link href={`/books/${book.id}`} className="shrink-0 rounded-[6px]" tabIndex={-1} aria-hidden>
              <BookCover title={book.title} authors={book.authors} src={book.cover_url} className="w-14" />
            </Link>
            <div className="min-w-0 flex-1">
              <Link href={`/books/${book.id}`} className="line-clamp-2 font-display leading-tight font-semibold text-ink hover:text-accent">
                {book.title}
              </Link>
              <VoteCount votes={book.votes ?? 0} total={vote.total} title={book.title} />
            </div>
          </li>
        ))}
      </ul>
      {!vote.closed && (
        <p className="text-sm text-ink-muted">
          Send friends the link:{" "}
          <Link href={path} className="font-medium break-all text-ink underline underline-offset-4">
            {pickVoteAddress(vote.code)}
          </Link>
        </p>
      )}
      <div className="flex flex-wrap items-start gap-2">
        {!vote.closed && <ShareLinkButton path={path} title={pickVoteHeading(vote.name)} label="Share the link" variant="primary" />}
        {pickVoteCard(vote) && (
          <SharePictureButton
            request={{
              endpoint: "/api/v1/share-card",
              payload: { kind: "pick_vote" },
              linkPath: path,
              fileName: shareCardFileName("pick_vote"),
              alt: PICK_VOTE_PICTURE.alt,
            }}
            label={PICK_VOTE_PICTURE.label}
            note={PICK_VOTE_PICTURE.note}
          />
        )}
      </div>
      <div className="flex flex-wrap items-center gap-2">
        {!vote.closed && (
          <AskFirstButton
            label="End it now"
            edge="start"
            question="End the vote now?"
            detail="Nobody can vote after that. The link shows how it went."
            confirmLabel="End the vote"
            action={closePickVoteAction}
            fields={{ code: vote.code }}
          />
        )}
        <AskFirstButton
          label="Delete"
          edge={vote.closed ? "start" : undefined}
          ariaLabel="Delete this vote"
          question="Delete this vote?"
          detail="Its votes go with it and the link stops working."
          confirmLabel="Delete"
          danger
          action={deletePickVoteAction}
          fields={{ code: vote.code }}
        />
      </div>
    </SectionCard>
  );
}
