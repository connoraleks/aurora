"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import type { Chapter } from "@/domain/chapters";
import { anchorText, chapterChoices } from "@/domain/discussion";
import { postCommentAction, type CommentFormState } from "./actions";

/**
 * New comment or reply. The spoiler level is a chapter when the book has a chapter list
 * ("Safe to read after Chapter 12"), starting on the chapter the writer is in; clubmates see the
 * comment once they finish it. Books without chapters fall back to a percent slider.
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
  /** Chapters the writer has reached. With any, the spoiler level is picked by chapter instead of percent. */
  chapters?: Chapter[];
}) {
  const floor = Math.ceil(parentAnchor);
  const { choices, selected } = chapterChoices(chapters, viewerPercent, parentAnchor);
  const byChapter = choices.length > 0;
  const [choice, setChoice] = useState(selected);
  const [percent, setPercent] = useState(Math.max(floor, Math.floor(viewerPercent)));
  const picked = byChapter ? choices[Math.min(Math.max(choice, 0), choices.length - 1)] : null;
  const anchor = picked ? Math.max(floor, picked.anchor) : percent;
  const pickerId = `safe-after-${parentId ?? "new"}`;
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
      {picked ? (
        <div className="flex flex-col gap-1.5 text-sm">
          <label htmlFor={pickerId} className="text-ink-muted">
            Safe to read after
          </label>
          <select
            id={pickerId}
            className="h-11 w-full max-w-sm rounded-xl border border-line bg-surface-sunken px-3 text-base text-ink sm:h-10 sm:text-[15px]"
            value={choice}
            onChange={(e) => setChoice(Number(e.target.value))}
          >
            {choices.map((c, i) => (
              <option key={c.title + i} value={i}>
                {c.title}
                {c.current ? " (where you are)" : ""}
              </option>
            ))}
          </select>
          <input type="hidden" name="anchorLabel" value={picked.title} />
          <p className="text-xs text-ink-muted">Clubmates see it once they finish that chapter.</p>
        </div>
      ) : (
        <>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2 text-sm text-ink-muted">
            <label className="flex items-center gap-2">
              <span>Spoilers up to</span>
              <input
                type="range"
                min={floor}
                max={100}
                step={1}
                value={percent}
                onChange={(e) => setPercent(Number(e.target.value))}
                className="w-32 accent-accent"
                aria-valuetext={anchorText(percent, null)}
              />
              <span className="w-14 font-medium text-ink tabular-nums">{anchorText(percent, null)}</span>
            </label>
            {!parentId && (
              <Input name="anchorLabel" maxLength={200} placeholder="Chapter (optional)" className="h-8 w-40 text-sm" aria-label="Chapter" />
            )}
          </div>
          {percent > viewerPercent && viewerPercent < 100 && (
            <p className="text-xs text-warning">That&apos;s past where you are, so you&apos;re tagging it for readers further along.</p>
          )}
        </>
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
