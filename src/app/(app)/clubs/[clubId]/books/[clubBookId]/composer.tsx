"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import type { Chapter } from "@/domain/chapters";
import { anchorText } from "@/domain/discussion";
import { postCommentAction, type CommentFormState } from "./actions";

/**
 * New comment or reply. The spoiler level defaults to where the writer is in the book;
 * they can lower it (to talk about earlier parts) but readers behind it won't see the comment.
 */
export function Composer({
  clubId,
  clubBookId,
  viewerPercent,
  parentId,
  parentAnchor = 0,
  onDone,
  chapters = [],
}: {
  clubId: string;
  clubBookId: string;
  viewerPercent: number;
  parentId?: string;
  parentAnchor?: number;
  onDone?: () => void;
  /** Chapters the writer has reached; picking one tags the comment and hides it until readers finish that chapter. */
  chapters?: Chapter[];
}) {
  const floor = Math.ceil(parentAnchor);
  const [anchor, setAnchor] = useState(Math.max(floor, Math.floor(viewerPercent)));
  const [chapterLabel, setChapterLabel] = useState("");
  const [state, action, pending] = useActionState<CommentFormState, FormData>(async (prev, data) => {
    const result = await postCommentAction(prev, data);
    if (result.posted) onDone?.();
    return result;
  }, {});

  return (
    <form action={action} key={state.posted} className="flex flex-col gap-3">
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="clubBookId" value={clubBookId} />
      <input type="hidden" name="parentId" value={parentId ?? ""} />
      <input type="hidden" name="anchorPercent" value={anchor} />
      <Textarea
        name="body"
        required
        maxLength={4000}
        placeholder={parentId ? "Write a reply…" : "What did you think so far?"}
        aria-label={parentId ? "Reply" : "Comment"}
        autoFocus={!!parentId}
        className={parentId ? "min-h-16" : undefined}
      />
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2 text-sm text-ink-muted">
        <label className="flex items-center gap-2">
          <span>Spoilers up to</span>
          <input
            type="range"
            min={floor}
            max={100}
            step={1}
            value={anchor}
            onChange={(e) => setAnchor(Number(e.target.value))}
            className="w-32 accent-accent"
            aria-valuetext={anchorText(anchor, null)}
          />
          <span className="w-14 font-medium text-ink tabular-nums">{anchorText(anchor, null)}</span>
        </label>
        {!parentId && chapters.length > 0 && (
          <select
            aria-label="About chapter"
            className="h-8 max-w-56 rounded-xl border border-line bg-surface-sunken px-2 text-sm text-ink"
            value={chapterLabel}
            onChange={(e) => {
              const c = chapters.find((ch) => ch.title === e.target.value);
              setChapterLabel(e.target.value);
              // Visible once readers reach the end of that chapter. Rounded up, never early.
              if (c) setAnchor(Math.max(floor, Math.min(100, Math.ceil(c.endPercent))));
            }}
          >
            <option value="">About a chapter (optional)</option>
            {chapters.map((c) => (
              <option key={c.index} value={c.title}>
                {c.title}
              </option>
            ))}
          </select>
        )}
        {!parentId &&
          (chapters.length > 0 ? (
            <input type="hidden" name="anchorLabel" value={chapterLabel} />
          ) : (
            <Input name="anchorLabel" maxLength={200} placeholder="Chapter (optional)" className="h-8 w-40 text-sm" aria-label="Chapter" />
          ))}
      </div>
      {anchor > viewerPercent && viewerPercent < 100 && (
        <p className="text-xs text-warning">That&apos;s past where you are, so you&apos;re tagging it for readers further along.</p>
      )}
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      <div className="flex gap-2">
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Posting…" : parentId ? "Reply" : "Post"}
        </Button>
        {onDone && (
          <Button type="button" size="sm" variant="ghost" onClick={onDone}>
            Cancel
          </Button>
        )}
      </div>
    </form>
  );
}
