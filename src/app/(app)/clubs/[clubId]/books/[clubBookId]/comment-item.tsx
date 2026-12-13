"use client";

import { useActionState, useState } from "react";
import { ReportButton } from "@/components/report-button";
import { Alert } from "@/components/ui/alert";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";
import { anchorText } from "@/domain/discussion";
import { displayText } from "@/domain/moderation";
import type { CommentRow } from "@/lib/data";
import { editCommentAction, moderateCommentAction, type CommentFormState } from "./actions";
import { Composer } from "./composer";

export interface CommentContext {
  clubId: string;
  clubBookId: string;
  viewerId: string;
  viewerPercent: number;
  isAdmin: boolean;
  filterProfanity: boolean;
}

const timeFmt = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

function ModerateButton({ ctx, commentId, op, label }: { ctx: CommentContext; commentId: string; op: string; label: string }) {
  return (
    <form action={moderateCommentAction}>
      <input type="hidden" name="clubId" value={ctx.clubId} />
      <input type="hidden" name="clubBookId" value={ctx.clubBookId} />
      <input type="hidden" name="commentId" value={commentId} />
      <input type="hidden" name="op" value={op} />
      <Button type="submit" size="sm" variant="ghost">
        {label}
      </Button>
    </form>
  );
}

function EditForm({ ctx, comment, onDone }: { ctx: CommentContext; comment: CommentRow; onDone: () => void }) {
  const [state, action, pending] = useActionState<CommentFormState, FormData>(async (prev, data) => {
    const result = await editCommentAction(prev, data);
    if (result.posted) onDone();
    return result;
  }, {});
  return (
    <form action={action} className="flex flex-col gap-2">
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
  const [mode, setMode] = useState<"view" | "reply" | "edit">("view");
  const mine = comment.author_id === ctx.viewerId;
  const name = comment.author?.display_name ?? "Former member";

  if (comment.deleted_at) {
    return <p className="py-2 text-sm text-ink-faint italic">Comment deleted.</p>;
  }

  return (
    <article id={`comment-${comment.id}`} className="flex scroll-mt-28 gap-3">
      <Avatar name={name} src={comment.author?.avatar_url} size="sm" />
      <div className="flex min-w-0 flex-1 flex-col gap-1.5">
        <header className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
          <span className="font-medium">{name}</span>
          <Badge tone={comment.anchor_percent > 0 ? "accent" : "neutral"} title="Spoiler level">
            {anchorText(comment.anchor_percent, comment.anchor_label)}
          </Badge>
          <time dateTime={comment.created_at} className="text-xs text-ink-faint">
            {timeFmt.format(new Date(comment.created_at))}
            {comment.edited_at && " · edited"}
          </time>
          {comment.hidden_at && <Badge tone="warning">Hidden by an admin</Badge>}
        </header>
        {note && <p className="text-xs text-ink-faint">{note}</p>}

        {mode === "edit" ? (
          <EditForm ctx={ctx} comment={comment} onDone={() => setMode("view")} />
        ) : (
          <p className="text-[15px] leading-relaxed break-words whitespace-pre-line">
            {mine ? comment.body : displayText(comment.body, ctx.filterProfanity)}
          </p>
        )}

        {mode === "view" && (
          <div className="-ml-3 flex flex-wrap">
            {canReply && (
              <Button size="sm" variant="ghost" onClick={() => setMode("reply")}>
                Reply
              </Button>
            )}
            {mine && (
              <>
                <Button size="sm" variant="ghost" onClick={() => setMode("edit")}>
                  Edit
                </Button>
                <ModerateButton ctx={ctx} commentId={comment.id} op="delete" label="Delete" />
              </>
            )}
            {ctx.isAdmin && !mine && (
              <ModerateButton ctx={ctx} commentId={comment.id} op={comment.hidden_at ? "unhide" : "hide"} label={comment.hidden_at ? "Unhide" : "Hide"} />
            )}
            {!mine && <ReportButton subjectType="comment" subjectId={comment.id} />}
          </div>
        )}
        {mode === "reply" && (
          <Composer
            clubId={ctx.clubId}
            clubBookId={ctx.clubBookId}
            viewerPercent={ctx.viewerPercent}
            parentId={comment.id}
            parentAnchor={Math.max(rootAnchor, comment.anchor_percent)}
            onDone={() => setMode("view")}
          />
        )}
      </div>
    </article>
  );
}
