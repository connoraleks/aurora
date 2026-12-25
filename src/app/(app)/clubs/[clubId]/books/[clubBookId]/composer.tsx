"use client";

import { useActionState, useId, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { Input, Textarea } from "@/components/ui/field";
import type { Chapter } from "@/domain/chapters";
import { POST_OFFLINE, anchorText, chapterChoices } from "@/domain/discussion";
import { aboutChoices, opensText, pagesSpot, percentSpot, type Spot } from "@/domain/passages";
import { postCommentAction, type CommentFormState } from "./actions";
import { wholePercent } from "@/domain/progress";

/**
 * The page's own comment box, folded to one row until it's wanted so the comments start on
 * the first screen (the iPhone app keeps it behind an "Add a comment" button for the same
 * reason). It starts open when there's nothing to read yet, and folds again once you post.
 */
export function NewComment({ startOpen, ...composer }: { startOpen: boolean } & Omit<Parameters<typeof Composer>[0], "parentId" | "parentAnchor" | "onDone">) {
  const [open, setOpen] = useState(startOpen);
  if (!open) {
    return (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="tap-target flex h-11 w-full items-center gap-2.5 rounded-2xl border border-field-edge bg-surface-sunken px-4 text-left text-base text-ink-faint transition-colors hover:text-ink-muted sm:text-[15px]"
      >
        <svg aria-hidden viewBox="0 0 20 20" className="size-4 shrink-0" fill="none" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round">
          <path d="M4 16l.8-3.2L13.6 4a1.4 1.4 0 0 1 2 0l.4.4a1.4 1.4 0 0 1 0 2L7.2 15.2 4 16z" />
        </svg>
        Add a comment
      </button>
    );
  }
  return (
    <Card>
      <CardBody>
        <Composer {...composer} focusOnOpen={!startOpen} onDone={startOpen ? undefined : () => setOpen(false)} />
      </CardBody>
    </Card>
  );
}

const picker = "h-11 rounded-xl border border-line bg-surface-sunken px-3 text-base text-ink sm:h-10 sm:text-[15px]";

type Place = {
  clubId: string;
  clubBookId: string;
  viewerPercent: number;
  /** Chapters the writer has reached. */
  chapters?: Chapter[];
  /** Pages in the writer's copy, to pick pages instead of percents. */
  totalPages?: number | null;
};

/**
 * A comment box. A new comment says what it is about (`About`); one under a passage is about
 * that passage; a reply in a plain thread picks how far it spoils (`SafeAfter`).
 */
export function Composer({
  parentId,
  parentAnchor = 0,
  passageId,
  passageLabel,
  onDone,
  focusOnOpen = false,
  ...place
}: Place & {
  parentId?: string;
  parentAnchor?: number;
  /** The passage this is written under. */
  passageId?: string;
  passageLabel?: string | null;
  onDone?: () => void;
  /** Put the cursor in the box as it appears (a reply always does). */
  focusOnOpen?: boolean;
}) {
  const [state, action, pending] = useActionState<CommentFormState, FormData>(async (prev, data) => {
    const result = await postCommentAction(prev, data).catch(() => ({ error: POST_OFFLINE }) as CommentFormState);
    if (result.posted) onDone?.();
    return result;
  }, {});

  return (
    // A failed post keeps what was typed (React would clear it); a posted one starts over with `key`.
    <form action={action} key={state.posted} onReset={(e) => e.preventDefault()} className="flex flex-col gap-3">
      <input type="hidden" name="clubId" value={place.clubId} />
      <input type="hidden" name="clubBookId" value={place.clubBookId} />
      <input type="hidden" name="parentId" value={parentId ?? ""} />
      <input type="hidden" name="passageId" value={passageId ?? ""} />
      <Textarea
        name="body"
        required
        maxLength={4000}
        placeholder={parentId ? "Write a reply…" : "What did you think?"}
        aria-label={parentId ? "Reply" : "Comment"}
        autoFocus={!!parentId || focusOnOpen}
        className={parentId || passageId ? "min-h-16" : undefined}
      />
      {passageId ? (
        <>
          {/* The database raises it to the passage's own place. */}
          <input type="hidden" name="anchorPercent" value={parentAnchor} />
          <input type="hidden" name="anchorLabel" value={passageLabel ?? ""} />
        </>
      ) : parentId ? (
        <SafeAfter {...place} parentAnchor={parentAnchor} />
      ) : (
        <About {...place} />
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

/** What's typed as a page, kept to digits and inside the book. */
const typedPage = (text: string, totalPages: number) => {
  const digits = text.replace(/\D/g, "");
  return Number(digits) > totalPages ? String(totalPages) : digits;
};
const pageNumber = (typed: string) => Number(typed) || 1;

/** What a new comment is about, and when that opens for everyone else. */
function About({ viewerPercent, chapters = [], totalPages = null }: Place) {
  const id = useId();
  const choices = aboutChoices(chapters, viewerPercent, totalPages);
  const [key, setKey] = useState(choices[0].key);
  const page = totalPages ? Math.max(1, Math.round((viewerPercent / 100) * totalPages)) : 1;
  const [first, setFirst] = useState(String(page));
  // One page until a last page is typed: it follows the first as that's typed, not on leaving it,
  // which would change the box under what's being typed next.
  const [typedLast, setLast] = useState<string | null>(null);
  const last = typedLast ?? first;
  const [percent, setPercent] = useState(wholePercent(viewerPercent));
  const picked = choices.find((c) => c.key === key) ?? choices[0];
  const spot: Spot =
    picked.spot ??
    (totalPages ? pagesSpot(pageNumber(first), pageNumber(last), totalPages, chapters) : percentSpot(percent, chapters));

  return (
    <div className="flex flex-col gap-2.5 text-sm">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <label htmlFor={id} className="text-ink-muted">
          About
        </label>
        <select id={id} className={`${picker} max-w-full min-w-0`} value={key} onChange={(e) => setKey(e.target.value)}>
          {choices.map((c) => (
            <option key={c.key} value={c.key}>
              {c.label}
            </option>
          ))}
        </select>
        {key === "pages" && totalPages && (
          <div className="flex items-center gap-2 text-ink-muted">
            <Input
              aria-label="First page"
              inputMode="numeric"
              value={first}
              onChange={(e) => {
                const typed = typedPage(e.target.value, totalPages);
                setFirst(typed);
                // Naming a page past the last one means that page.
                if (pageNumber(typed) > pageNumber(last)) setLast(null);
              }}
              onBlur={() => setFirst(String(pageNumber(first)))}
              className="h-11 w-20 text-base sm:h-10"
            />
            to
            <Input
              aria-label="Last page"
              inputMode="numeric"
              value={last}
              onChange={(e) => setLast(typedPage(e.target.value, totalPages))}
              onBlur={() => setLast(pageNumber(last) > pageNumber(first) ? last : null)}
              className="h-11 w-20 text-base sm:h-10"
            />
          </div>
        )}
        {key === "percent" && (
          <label className="flex items-center gap-2 text-ink-muted">
            <input
              type="range"
              min={0}
              max={100}
              step={1}
              value={percent}
              onChange={(e) => setPercent(Number(e.target.value))}
              className="w-32 accent-accent"
              aria-label="Place in the book"
              aria-valuetext={anchorText(percent, null)}
            />
            <span className="w-14 font-medium text-ink tabular-nums">{anchorText(percent, null)}</span>
          </label>
        )}
      </div>
      <input type="hidden" name="about" value={spot.kind} />
      <input type="hidden" name="fromPercent" value={spot.from} />
      <input type="hidden" name="anchorPercent" value={spot.to} />
      <input type="hidden" name="anchorLabel" value={spot.label ?? ""} />
      <p className="text-xs text-ink-muted">🔒 {opensText(spot)}</p>
      {!picked.spot && spot.to > viewerPercent && viewerPercent < 100 && <PastYou />}
    </div>
  );
}

function PastYou() {
  return <p className="text-xs text-warning">That&apos;s past where you are, so you&apos;re tagging it for readers further along.</p>;
}

/**
 * How far a reply in a plain thread spoils: a chapter when the book has a chapter list ("Safe to
 * read after Chapter 12"), never before what it answers. Books without chapters fall back to a
 * percent slider.
 */
function SafeAfter({ viewerPercent, chapters = [], parentAnchor }: Place & { parentAnchor: number }) {
  const floor = Math.ceil(parentAnchor);
  const { choices, selected } = chapterChoices(chapters, viewerPercent, parentAnchor);
  const [choice, setChoice] = useState(selected);
  const [percent, setPercent] = useState(Math.max(floor, wholePercent(viewerPercent)));
  const picked = choices.length > 0 ? choices[Math.min(Math.max(choice, 0), choices.length - 1)] : null;
  const pickerId = useId();
  if (picked) {
    return (
      <div className="flex flex-col gap-1.5 text-sm">
        <input type="hidden" name="anchorPercent" value={Math.max(floor, picked.anchor)} />
        <label htmlFor={pickerId} className="text-ink-muted">
          Safe to read after
        </label>
        <select id={pickerId} className={`${picker} w-full max-w-sm`} value={choice} onChange={(e) => setChoice(Number(e.target.value))}>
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
    );
  }
  return (
    <>
      <input type="hidden" name="anchorPercent" value={percent} />
      <label className="flex items-center gap-2 text-sm text-ink-muted">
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
      {percent > viewerPercent && viewerPercent < 100 && <PastYou />}
    </>
  );
}
