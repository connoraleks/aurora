"use client";

import Link from "next/link";
import { useEffect, useRef, useState, useTransition, type ReactNode } from "react";
import { deleteReviewReplyAction, loadReviewThreadAction, postReviewReplyAction } from "@/app/(app)/friends/actions";
import { CheerButtons } from "@/components/cheer-buttons";
import { ReportForm } from "@/components/report-button";
import { AskFirst } from "@/components/ui/ask-first";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Textarea } from "@/components/ui/field";
import { MoreMenu, MoreMenuItem } from "@/components/ui/more-menu";
import { openOwnMenu } from "@/components/ui/right-click-menu";
import { displayText } from "@/domain/moderation";
import { noteTime } from "@/domain/profile-space";
import { percentText } from "@/domain/progress";
import { REVIEW_REPLY_MAX, replyLabel, reviewShieldText, reviewWaitsText, type ReviewCard, type ReviewReply } from "@/domain/reviews";
import { firstName } from "@/domain/words";
import { cn } from "@/lib/cn";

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
      <ReviewReplies
        card={card}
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
      />
    </>
  );
}

/**
 * The row under a review (when, the cheers, the Reply button), the newest reply as one line,
 * and the thread itself once it's open: a flat list anyone who can see the review may read
 * and add to.
 */
function ReviewReplies({
  card,
  viewerId,
  filterProfanity,
  lead,
  covered,
  replies: loaded,
  startOpen,
}: {
  card: ReviewCard;
  viewerId: string | null;
  filterProfanity: boolean;
  lead: ReactNode;
  /** Partway through the same book: no preview line and no thread until they ask. */
  covered: boolean;
  replies?: ReviewReply[];
  startOpen: boolean;
}) {
  const [open, setOpen] = useState(startOpen);
  const [replies, setReplies] = useState<ReviewReply[] | null>(loaded ?? null);
  const [count, setCount] = useState(card.reply_count);
  const [loading, startLoading] = useTransition();
  const [problem, setProblem] = useState<string | null>(null);
  const first = firstName(card.user.display_name);
  const mine = card.user.id === viewerId;

  // The page reloaded with a new count (somebody else answered): the server's number wins.
  const [seenCount, setSeenCount] = useState(card.reply_count);
  if (seenCount !== card.reply_count) {
    setSeenCount(card.reply_count);
    setCount(card.reply_count);
  }

  function load() {
    startLoading(async () => {
      const thread = await loadReviewThreadAction(card.id);
      if (!thread) {
        setProblem("That review isn't there anymore.");
        return;
      }
      setProblem(null);
      setReplies(thread.replies);
      setCount(thread.replies.length);
    });
  }

  function toggle() {
    const next = !open;
    setOpen(next);
    if (next && replies === null) load();
  }

  const preview = !open && !covered && card.last_reply && count > 0 ? card.last_reply : null;
  return (
    <>
      <span className="flex flex-wrap items-center gap-x-3 gap-y-2">
        {lead}
        {!covered && (
          <button
            type="button"
            aria-expanded={open}
            onClick={toggle}
            className={cn(
              "tap-target inline-flex h-7 items-center gap-1.5 rounded-full border px-2.5 text-xs font-medium transition-colors",
              open ? "border-accent bg-accent-soft text-ink" : "border-line text-ink-muted hover:border-line-strong",
            )}
          >
            <svg aria-hidden viewBox="0 0 24 24" className="size-3.5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
              <path d="M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-7l-4 3.5V17H6a2 2 0 0 1-2-2z" />
            </svg>
            {replyLabel(count)}
          </button>
        )}
      </span>
      {preview && (
        <button type="button" onClick={toggle} className="flex min-w-0 max-w-full items-baseline gap-1.5 self-start text-left text-xs text-ink-faint hover:text-ink-muted">
          <span className="shrink-0 font-semibold text-ink-muted">{firstName(preview.author_name)}</span>
          <span className="truncate">{displayText(preview.body, filterProfanity)}</span>
        </button>
      )}
      {open && !covered && (
        <div className="flex animate-settle-in flex-col gap-3 border-l-2 border-line pl-3.5">
          {replies === null && !problem && <p className="text-xs text-ink-faint">{loading ? "Loading replies…" : ""}</p>}
          {problem && <ErrorText>{problem}</ErrorText>}
          {replies && replies.length > 0 && (
            <ul className="flex flex-col gap-3">
              {replies.map((r) => (
                <ReplyItem
                  key={r.id}
                  reply={r}
                  copyId={card.id}
                  reviewerId={card.user.id}
                  viewerId={viewerId}
                  filterProfanity={filterProfanity}
                  onGone={() => {
                    setReplies((list) => (list ?? []).filter((x) => x.id !== r.id));
                    setCount((n) => Math.max(0, n - 1));
                  }}
                />
              ))}
            </ul>
          )}
          {replies && viewerId && (
            <ReplyForm
              copyId={card.id}
              placeholder={mine ? "Answer your friends…" : `Reply to ${first}…`}
              onPosted={(list) => {
                setReplies(list);
                setCount(list.length);
              }}
            />
          )}
          {replies && !mine && (
            <Link href={`/messages/with/${card.user.username}`} prefetch={false} className="self-start text-xs text-ink-faint underline underline-offset-2 hover:text-ink-muted">
              Message {first} privately instead
            </Link>
          )}
        </div>
      )}
    </>
  );
}

function ReplyForm({ copyId, placeholder, onPosted }: { copyId: string; placeholder: string; onPosted: (replies: ReviewReply[]) => void }) {
  const [body, setBody] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const [pending, start] = useTransition();
  return (
    <form
      className="flex flex-col gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        if (!body.trim() || pending) return;
        start(async () => {
          const result = await postReviewReplyAction(copyId, body);
          if (result.error) {
            setProblem(result.error);
            return;
          }
          setProblem(null);
          setBody("");
          if (result.thread) onPosted(result.thread.replies);
        });
      }}
    >
      <Textarea
        name="body"
        rows={2}
        maxLength={REVIEW_REPLY_MAX}
        value={body}
        onChange={(e) => setBody(e.target.value)}
        placeholder={placeholder}
        aria-label={placeholder.replace("…", "")}
        className="min-h-16"
      />
      {problem && <ErrorText>{problem}</ErrorText>}
      <div className="flex items-center justify-between gap-3">
        <span className="text-xs text-ink-faint tabular-nums">{body.length > REVIEW_REPLY_MAX - 200 ? `${body.length}/${REVIEW_REPLY_MAX}` : ""}</span>
        <Button type="submit" size="sm" disabled={pending || !body.trim()}>
          {pending ? "Posting…" : "Reply"}
        </Button>
      </div>
    </form>
  );
}

/** One reply: Delete for its writer and for the reviewer, Report for everyone but its writer. */
function ReplyItem({
  reply,
  copyId,
  reviewerId,
  viewerId,
  filterProfanity,
  onGone,
}: {
  reply: ReviewReply;
  copyId: string;
  reviewerId: string;
  viewerId: string | null;
  filterProfanity: boolean;
  onGone: () => void;
}) {
  const [removing, setRemoving] = useState(false);
  const [reporting, setReporting] = useState(false);
  const mine = reply.author.id === viewerId;
  const canRemove = mine || reviewerId === viewerId;
  const name = reply.author.display_name;
  // A reply you just posted scrolls into view once, so the thread doesn't hide it.
  const row = useRef<HTMLLIElement>(null);
  useEffect(() => {
    if (mine && Date.now() - Date.parse(reply.created_at) < 5000) row.current?.scrollIntoView({ block: "nearest" });
  }, [mine, reply.created_at]);
  return (
    <li ref={row} data-own-menu onContextMenu={openOwnMenu} className="flex scroll-mb-28 gap-2.5 sm:scroll-mb-6">
      <Link href={`/people/${reply.author.username}`} className="shrink-0" tabIndex={-1} aria-hidden>
        <Avatar name={name} src={reply.author.avatar_url} size="sm" className="size-7 text-[10px]" />
      </Link>
      <div className="flex min-w-0 flex-1 flex-col gap-0.5">
        <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5">
          <Link href={`/people/${reply.author.username}`} className="text-sm font-semibold text-ink hover:text-accent">
            {name}
          </Link>
          {reply.author.id === reviewerId && <Badge>Reviewer</Badge>}
          <time dateTime={reply.created_at} className="text-xs text-ink-faint">
            {noteTime(reply.created_at)}
          </time>
          {viewerId && (
            <span className="-my-1 ml-auto">
              <MoreMenu label={`More for ${mine ? "your" : `${name}'s`} reply`}>
                {canRemove && (
                  <MoreMenuItem danger onSelect={() => setRemoving(true)}>
                    Delete
                  </MoreMenuItem>
                )}
                {!mine && (
                  <MoreMenuItem danger onSelect={() => setReporting(true)}>
                    Report
                  </MoreMenuItem>
                )}
              </MoreMenu>
            </span>
          )}
        </div>
        <p className="text-sm whitespace-pre-line break-words text-ink-muted">{displayText(reply.body, filterProfanity)}</p>
        {removing && (
          <AskFirst
            question="Delete this reply?"
            detail="It's deleted for good."
            confirmLabel="Delete"
            danger
            action={async () => {
              const result = await deleteReviewReplyAction(reply.id, copyId);
              if (result.error) return result;
              onGone();
            }}
            fields={{}}
            onCancel={() => setRemoving(false)}
          />
        )}
        {reporting && <ReportForm subjectType="review_reply" subjectId={reply.id} onCancel={() => setReporting(false)} />}
      </div>
    </li>
  );
}
