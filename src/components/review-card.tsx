"use client";

import { useState, type ReactNode } from "react";
import { deleteReviewReplyAction, loadReviewThreadAction, postReviewReplyAction } from "@/app/(app)/friends/actions";
import { CheerButtons } from "@/components/cheer-buttons";
import { ReplyThread } from "@/components/reply-thread";
import { Button } from "@/components/ui/button";
import { displayText } from "@/domain/moderation";
import { percentText } from "@/domain/progress";
import { REVIEW_REPLY_MAX, reviewShieldText, reviewWaitsText, type ReviewCard, type ReviewReply } from "@/domain/reviews";
import { firstName } from "@/domain/words";

/**
 * Everything under a review's headline, wherever one shows (Friends > Activity, a book's page,
 * the review's own page): what they thought, the three cheers, and the replies, which open in
 * place. While you are partway through the same book the words and the replies stay covered
 * until you finish or ask to see them.
 */
export function ReviewBody({
  card,
  viewerId,
  filterProfanity,
  time,
  words = true,
  replies,
  startOpen = false,
}: {
  card: ReviewCard;
  viewerId: string | null;
  filterProfanity: boolean;
  /** When it happened, already formatted: sits before the cheers. */
  time?: ReactNode;
  /** false where the page shows the review's words itself (the book's page). */
  words?: boolean;
  /** The replies, when the page loaded them with the review (its own page). */
  replies?: ReviewReply[];
  startOpen?: boolean;
}) {
  const [shown, setShown] = useState(false);
  const mine = card.user.id === viewerId;
  const first = firstName(card.user.display_name);
  const covered = !mine && card.my_percent != null && !shown;
  const tags = [...card.moods, card.pace && `${card.pace} pace`].filter(Boolean);
  const cheers = <CheerButtons copyId={card.id} cheers={card.cheers} viewerId={viewerId} readOnly={mine} />;

  if (card.waits) {
    return (
      <>
        <p className="text-sm text-ink-faint">{reviewWaitsText(first)}</p>
        <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
          {time}
          {cheers}
        </span>
      </>
    );
  }
  return (
    <>
      {words && tags.length > 0 && <p className="text-xs text-ink-faint first-letter:uppercase">{tags.join(" · ")}</p>}
      {covered ? (
        <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2 rounded-xl border border-line bg-surface-sunken px-3.5 py-3 text-sm text-ink-muted">
          <span className="min-w-0 flex-1 basis-52">{reviewShieldText(percentText(card.my_percent ?? 0), first, Boolean(card.review))}</span>
          <Button size="sm" variant="secondary" onClick={() => setShown(true)}>
            Show anyway
          </Button>
        </div>
      ) : (
        words &&
        card.review &&
        (card.review_has_spoilers ? (
          <details className="text-sm text-ink-muted">
            <summary className="cursor-pointer text-ink-faint hover:text-ink">Contains spoilers. Show review</summary>
            <p className="mt-2 whitespace-pre-line break-words">{displayText(card.review, filterProfanity)}</p>
          </details>
        ) : (
          <p className="text-sm whitespace-pre-line break-words text-ink-muted">{displayText(card.review, filterProfanity)}</p>
        ))
      )}
      <ReplyThread
        owner={card.user}
        ownerBadge="Reviewer"
        reportType="review_reply"
        gone="That review isn't there anymore."
        max={REVIEW_REPLY_MAX}
        count={card.reply_count}
        lastReply={card.last_reply}
        viewerId={viewerId}
        filterProfanity={filterProfanity}
        lead={
          <>
            {time}
            {cheers}
          </>
        }
        covered={covered}
        replies={replies}
        startOpen={startOpen}
        actions={{
          load: async () => (await loadReviewThreadAction(card.id))?.replies ?? null,
          post: async (body) => {
            const result = await postReviewReplyAction(card.id, body);
            return { error: result.error, replies: result.thread?.replies };
          },
          remove: (replyId) => deleteReviewReplyAction(replyId, card.id),
        }}
      />
    </>
  );
}
