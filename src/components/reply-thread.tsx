"use client";

import Link from "next/link";
import { useEffect, useRef, useState, useTransition, type ReactNode } from "react";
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
import { replyLabel } from "@/domain/reviews";
import { firstName } from "@/domain/words";
import { cn } from "@/lib/cn";

/**
 * One flat thread of replies under something a reader shared: a review, or a shelf. The same
 * rows, form, Delete and Report wherever it shows, so the two can't drift apart. What it sits
 * under says how to load, post and remove (`actions`), what its owner is called in the thread
 * (`ownerBadge`) and what a report is filed as (`reportType`).
 */

export interface ThreadPerson {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
}

export interface ThreadReply {
  id: string;
  author: ThreadPerson;
  body: string;
  created_at: string;
}

export interface ReplyThreadActions {
  /** Every reply, oldest first; null when what they're under is gone. */
  load: () => Promise<ThreadReply[] | null>;
  /** Posts one, and answers with the thread as it stands. */
  post: (body: string) => Promise<{ error?: string; replies?: ThreadReply[] }>;
  remove: (replyId: string) => Promise<{ error?: string }>;
}

interface ThreadAbout {
  /** Whose review or shelf it is: they may remove any reply, and are marked in the thread. */
  owner: Pick<ThreadPerson, "id" | "username" | "display_name">;
  ownerBadge: string;
  reportType: "review_reply" | "shelf_reply";
  /** The longest reply. */
  max: number;
  viewerId: string | null;
  filterProfanity: boolean;
  actions: ReplyThreadActions;
}

/**
 * The row under a review (when, the cheers, the Reply button), the newest reply as one line,
 * and the thread itself once it's open: a flat list anyone who can see it may read and add to.
 */
export function ReplyThread({
  count: serverCount,
  lastReply,
  lead,
  covered = false,
  replies: loaded,
  startOpen = false,
  gone,
  ...about
}: ThreadAbout & {
  count: number;
  lastReply: { author_name: string; body: string } | null;
  lead: ReactNode;
  /** Partway through the same book: no preview line and no thread until they ask. */
  covered?: boolean;
  /** The replies, when the page loaded them with what they're under. */
  replies?: ThreadReply[];
  startOpen?: boolean;
  /** What to say when it can't be loaded anymore. */
  gone: string;
}) {
  const [open, setOpen] = useState(startOpen);
  const [replies, setReplies] = useState<ThreadReply[] | null>(loaded ?? null);
  const [count, setCount] = useState(serverCount);
  const [loading, startLoading] = useTransition();
  const [problem, setProblem] = useState<string | null>(null);

  // The page reloaded with a new count (somebody else answered): the server's number wins.
  const [seenCount, setSeenCount] = useState(serverCount);
  if (seenCount !== serverCount) {
    setSeenCount(serverCount);
    setCount(serverCount);
  }

  function load() {
    startLoading(async () => {
      const list = await about.actions.load();
      if (!list) {
        setProblem(gone);
        return;
      }
      setProblem(null);
      setReplies(list);
      setCount(list.length);
    });
  }

  function toggle() {
    const next = !open;
    setOpen(next);
    if (next && replies === null) load();
  }

  const preview = !open && !covered && lastReply && count > 0 ? lastReply : null;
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
            <ReplyIcon />
            {replyLabel(count)}
          </button>
        )}
      </span>
      {preview && (
        <button type="button" onClick={toggle} className="flex min-w-0 max-w-full items-baseline gap-1.5 self-start text-left text-xs text-ink-faint hover:text-ink-muted">
          <span className="shrink-0 font-semibold text-ink-muted">{firstName(preview.author_name)}</span>
          <span className="truncate">{displayText(preview.body, about.filterProfanity)}</span>
        </button>
      )}
      {open && !covered && (
        <div className="flex animate-settle-in flex-col gap-3 border-l-2 border-line pl-3.5">
          {replies === null && !problem && <p className="text-xs text-ink-faint">{loading ? "Loading replies…" : ""}</p>}
          {problem && <ErrorText>{problem}</ErrorText>}
          {replies && (
            <ReplyList
              {...about}
              replies={replies}
              onChange={(list) => {
                setReplies(list);
                setCount(list.length);
              }}
            />
          )}
        </div>
      )}
    </>
  );
}

/** The speech bubble on the Reply button, and beside a count of replies. */
export function ReplyIcon() {
  return (
    <svg aria-hidden viewBox="0 0 24 24" className="size-3.5" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-7l-4 3.5V17H6a2 2 0 0 1-2-2z" />
    </svg>
  );
}

/**
 * The replies themselves, the box to add one, and the way to a private message instead.
 * `canWrite` is false for someone who may read the thread but not add to it.
 */
export function ReplyList({
  replies,
  onChange,
  canWrite = true,
  empty,
  ...about
}: ThreadAbout & {
  replies: ThreadReply[];
  onChange: (replies: ThreadReply[]) => void;
  canWrite?: boolean;
  /** What to say with no replies yet, where the thread is always open (a shelf's page). */
  empty?: ReactNode;
}) {
  const { owner, viewerId } = about;
  const mine = owner.id === viewerId;
  const first = firstName(owner.display_name);
  return (
    <>
      {replies.length === 0 && empty}
      {replies.length > 0 && (
        <ul className="flex flex-col gap-3">
          {replies.map((r) => (
            <ReplyItem key={r.id} reply={r} {...about} onGone={() => onChange(replies.filter((x) => x.id !== r.id))} />
          ))}
        </ul>
      )}
      {viewerId && canWrite && <ReplyForm max={about.max} placeholder={mine ? "Answer your friends…" : `Reply to ${first}…`} post={about.actions.post} onPosted={onChange} />}
      {viewerId && !mine && (
        <Link href={`/messages/with/${owner.username}`} prefetch={false} className="self-start text-xs text-ink-faint underline underline-offset-2 hover:text-ink-muted">
          Message {first} privately instead
        </Link>
      )}
    </>
  );
}

function ReplyForm({ max, placeholder, post, onPosted }: { max: number; placeholder: string; post: ReplyThreadActions["post"]; onPosted: (replies: ThreadReply[]) => void }) {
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
          const result = await post(body);
          if (result.error) {
            setProblem(result.error);
            return;
          }
          setProblem(null);
          setBody("");
          if (result.replies) onPosted(result.replies);
        });
      }}
    >
      <Textarea
        name="body"
        rows={2}
        maxLength={max}
        value={body}
        onChange={(e) => setBody(e.target.value)}
        placeholder={placeholder}
        aria-label={placeholder.replace("…", "")}
        className="min-h-16"
      />
      {problem && <ErrorText>{problem}</ErrorText>}
      <div className="flex items-center justify-between gap-3">
        <span className="text-xs text-ink-faint tabular-nums">{body.length > max - 200 ? `${body.length}/${max}` : ""}</span>
        <Button type="submit" size="sm" disabled={pending || !body.trim()}>
          {pending ? "Posting…" : "Reply"}
        </Button>
      </div>
    </form>
  );
}

/** One reply: Delete for its writer and for whoever it's under, Report for everyone but its writer. */
function ReplyItem({ reply, owner, ownerBadge, reportType, viewerId, filterProfanity, actions, onGone }: ThreadAbout & { reply: ThreadReply; onGone: () => void }) {
  const [removing, setRemoving] = useState(false);
  const [reporting, setReporting] = useState(false);
  const mine = reply.author.id === viewerId;
  const canRemove = mine || owner.id === viewerId;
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
          {reply.author.id === owner.id && <Badge>{ownerBadge}</Badge>}
          {/* "3 h ago" and the day depend on the reader's clock and time zone, which the server doesn't have. */}
          <time dateTime={reply.created_at} className="text-xs text-ink-faint" suppressHydrationWarning>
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
              const result = await actions.remove(reply.id);
              if (result.error) return result;
              onGone();
            }}
            fields={{}}
            onCancel={() => setRemoving(false)}
          />
        )}
        {reporting && <ReportForm subjectType={reportType} subjectId={reply.id} onCancel={() => setReporting(false)} />}
      </div>
    </li>
  );
}
