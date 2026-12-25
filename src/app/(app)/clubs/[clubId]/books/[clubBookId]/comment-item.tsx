"use client";

import { useActionState, useState } from "react";
import { ReportForm } from "@/components/report-button";
import { MoreMenu, MoreMenuDivider, MoreMenuItem, MoreMenuSubmit } from "@/components/ui/more-menu";
import { openOwnMenu } from "@/components/ui/right-click-menu";
import { Alert } from "@/components/ui/alert";
import { AskFirst } from "@/components/ui/ask-first";
import { PersonLink, PersonPhotoLink } from "@/components/person-link";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";
import type { Chapter } from "@/domain/chapters";
import { anchorChip, type DiscussionNews, isNewComment, REACTION_LABELS, type ReactionTally, tallyReactions } from "@/domain/discussion";
import { displayText } from "@/domain/moderation";
import type { CommentRow } from "@/lib/data";
import { editCommentAction, moderateCommentAction, toggleReactionAction, type CommentFormState } from "./actions";
import { Composer } from "./composer";

export interface CommentContext {
  clubId: string;
  clubBookId: string;
  viewerId: string;
  viewerPercent: number;
  isAdmin: boolean;
  filterProfanity: boolean;
  /** Chapters the viewer has reached, for picking a reply's spoiler level. */
  chapters: Chapter[];
  /** Pages in the viewer's copy, for "Page 112". Null when nobody knows. */
  totalPages: number | null;
  /** What counts as new for this sitting. */
  news: DiscussionNews;
}

const timeFmt = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

/** A row of the comment's three-dot menu that deletes, hides or brings back the comment. */
function ModerateItem({ ctx, commentId, op, label, danger = false }: { ctx: CommentContext; commentId: string; op: string; label: string; danger?: boolean }) {
  return (
    <form action={moderateCommentAction}>
      <input type="hidden" name="clubId" value={ctx.clubId} />
      <input type="hidden" name="clubBookId" value={ctx.clubBookId} />
      <input type="hidden" name="commentId" value={commentId} />
      <input type="hidden" name="op" value={op} />
      <MoreMenuSubmit danger={danger}>{label}</MoreMenuSubmit>
    </form>
  );
}

/** One reaction as a pill: the count when anyone chose it, pressed when you did. Tapping toggles yours. */
function ReactionButton({ ctx, commentId, tally }: { ctx: CommentContext; commentId: string; tally: ReactionTally }) {
  const label = REACTION_LABELS[tally.kind];
  return (
    <form action={toggleReactionAction}>
      <input type="hidden" name="clubId" value={ctx.clubId} />
      <input type="hidden" name="clubBookId" value={ctx.clubBookId} />
      <input type="hidden" name="commentId" value={commentId} />
      <input type="hidden" name="kind" value={tally.kind} />
      <input type="hidden" name="on" value={tally.mine ? "0" : "1"} />
      <Button
        type="submit"
        size="sm"
        variant="secondary"
        // Pressed says it's yours; the name is what's on the pill ("Love 2").
        aria-pressed={tally.mine}
        className={tally.mine ? "border-accent text-accent" : undefined}
      >
        {label}
        {tally.count > 0 && <span className="tabular-nums">&nbsp;{tally.count}</span>}
      </Button>
    </form>
  );
}

function EditForm({ ctx, comment, onDone }: { ctx: CommentContext; comment: CommentRow; onDone: () => void }) {
  const [state, action, pending] = useActionState<CommentFormState, FormData>(async (prev, data) => {
    const result = await editCommentAction(prev, data).catch(
      () => ({ error: "Couldn't save that edit. Check your connection and try again." }) as CommentFormState,
    );
    if (result.posted) onDone();
    return result;
  }, {});
  return (
    // A failed save keeps the edit; React would put the old words back.
    <form action={action} onReset={(e) => e.preventDefault()} className="flex flex-col gap-2">
      <input type="hidden" name="clubId" value={ctx.clubId} />
      <input type="hidden" name="clubBookId" value={ctx.clubBookId} />
      <input type="hidden" name="commentId" value={comment.id} />
      <Textarea name="body" defaultValue={comment.body} required maxLength={4000} aria-label="Edit comment" autoFocus />
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex gap-2">
        <Button type="submit" size="sm" disabled={pending}>
          Save
        </Button>
        <Button type="button" size="sm" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
      </div>
    </form>
  );
}

export function CommentItem({
  ctx,
  comment,
  rootAnchor,
  canReply,
  note,
}: {
  ctx: CommentContext;
  comment: CommentRow;
  rootAnchor: number;
  canReply: boolean;
  note?: string;
}) {
  const [mode, setMode] = useState<"view" | "reply" | "edit" | "report" | "delete">("view");
  const [reacting, setReacting] = useState(false);
  const mine = comment.author_id === ctx.viewerId;
  const isNew = isNewComment(comment, ctx.news, ctx.viewerId);
  const tallies = tallyReactions(comment.reactions, ctx.viewerId);
  const shown = tallies.filter((t) => t.count > 0 || reacting);
  const name = comment.author?.display_name ?? "Former member";

  if (comment.deleted_at) {
    return <p className="py-2 text-sm text-ink-faint italic">Comment deleted.</p>;
  }

  return (
    <article id={`comment-${comment.id}`} data-own-menu onContextMenu={openOwnMenu} className="flex scroll-mt-28 gap-3">
      <PersonPhotoLink person={comment.author} name={name} />
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        <header className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
          <PersonLink username={comment.author?.username} className="font-medium">
            {name}
          </PersonLink>
          <Badge tone={comment.anchor_percent > 0 ? "accent" : "neutral"} title="Spoiler level">
            {anchorChip(comment.anchor_percent, comment.anchor_label)}
          </Badge>
          <time dateTime={comment.created_at} className="text-xs text-ink-faint">
            {timeFmt.format(new Date(comment.created_at))}
            {comment.edited_at && " · edited"}
          </time>
          {comment.hidden_at && <Badge tone="warning">Hidden by an admin</Badge>}
          {isNew && <span className="ml-auto text-xs font-semibold tracking-[0.12em] text-accent uppercase">New</span>}
        </header>
        {note && <p className="text-xs text-ink-faint">{note}</p>}

        {mode === "edit" ? (
          <EditForm ctx={ctx} comment={comment} onDone={() => setMode("view")} />
        ) : (
          <p className="text-[15px] leading-relaxed break-words whitespace-pre-line">
            {mine ? comment.body : displayText(comment.body, ctx.filterProfanity)}
          </p>
        )}

        {mode === "view" && shown.length > 0 && (
          <div className="flex flex-wrap gap-2 pt-1">
            {shown.map((t) => (
              <ReactionButton key={t.kind} ctx={ctx} commentId={comment.id} tally={t} />
            ))}
          </div>
        )}
        {mode === "view" && (
          // The everyday two, then a three-dot menu for the rest (as in the iPhone app):
          // Delete no longer sits a thumb's width from Reply.
          <div className="-ml-3.5 flex flex-wrap items-center">
            {!reacting && tallies.some((t) => t.count === 0) && (
              <Button size="sm" variant="ghost" onClick={() => setReacting(true)}>
                React
              </Button>
            )}
            {canReply && (
              <Button size="sm" variant="ghost" onClick={() => setMode("reply")}>
                Reply
              </Button>
            )}
            <MoreMenu label={`More for ${mine ? "your" : `${name}'s`} comment`} align="left">
              {mine && (
                <>
                  <MoreMenuItem onSelect={() => setMode("edit")}>Edit</MoreMenuItem>
                  <MoreMenuDivider />
                  <MoreMenuItem danger onSelect={() => setMode("delete")}>
                    Delete
                  </MoreMenuItem>
                </>
              )}
              {ctx.isAdmin && !mine && (
                <ModerateItem ctx={ctx} commentId={comment.id} op={comment.hidden_at ? "unhide" : "hide"} label={comment.hidden_at ? "Unhide" : "Hide from the club"} />
              )}
              {!mine && (
                <MoreMenuItem danger onSelect={() => setMode("report")}>
                  Report
                </MoreMenuItem>
              )}
            </MoreMenu>
          </div>
        )}
        {mode === "delete" && (
          <AskFirst
            question="Delete your comment?"
            detail="Replies to it stay."
            confirmLabel="Delete"
            danger
            action={moderateCommentAction}
            fields={{ clubId: ctx.clubId, clubBookId: ctx.clubBookId, commentId: comment.id, op: "delete" }}
            onCancel={() => setMode("view")}
          />
        )}
        {mode === "report" && <ReportForm subjectType="comment" subjectId={comment.id} onCancel={() => setMode("view")} />}
        {mode === "reply" && (
          <Composer
            clubId={ctx.clubId}
            clubBookId={ctx.clubBookId}
            viewerPercent={ctx.viewerPercent}
            parentId={comment.id}
            parentAnchor={Math.max(rootAnchor, comment.anchor_percent)}
            chapters={ctx.chapters}
            // Under a passage a reply is as locked as what it answers, with nothing to pick.
            passageId={comment.passage_id ?? undefined}
            passageLabel={comment.anchor_label}
            onDone={() => setMode("view")}
          />
        )}
      </div>
    </article>
  );
}
