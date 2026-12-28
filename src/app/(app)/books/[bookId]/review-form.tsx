"use client";

import { useState, useTransition } from "react";
import { Star } from "@/components/star-rating";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/field";
import { save } from "@/components/ui/save-form";
import { useKeptForm } from "@/components/use-kept-form";
import { MAX_MOODS, MOODS, MOODS_FULL, PACES, formatStars, type Mood, type Pace } from "@/domain/reviews";
import { cn } from "@/lib/cn";
import { clearReviewAction, removeFromShelfAction, saveReviewAction, type FormState } from "../actions";

export interface ReviewValues {
  rating: number | null;
  review: string | null;
  review_has_spoilers: boolean;
  moods: string[];
  pace: Pace | null;
}

const chip = "rounded-full border px-3 py-1 text-sm font-medium capitalize transition-colors";

const NOT_RATED = "Not rated";

/** Half-star picker: each star has a left (half) and right (full) target. */
export function RatingInput({ value, onChange }: { value: number | null; onChange: (v: number | null) => void }) {
  const [hover, setHover] = useState<number | null>(null);
  const shown = hover ?? value ?? 0;
  return (
    <div className="flex items-center gap-3">
      <div className="flex" role="radiogroup" aria-label="Rating" onMouseLeave={() => setHover(null)}>
        {[1, 2, 3, 4, 5].map((i) => (
          <span key={i} className="relative">
            <Star fill={shown >= i * 2 ? 1 : shown >= i * 2 - 1 ? 0.5 : 0} className="size-8" />
            {[i * 2 - 1, i * 2].map((v) => (
              <button
                key={v}
                type="button"
                role="radio"
                aria-checked={value === v}
                aria-label={formatStars(v)}
                onMouseEnter={() => setHover(v)}
                onFocus={() => setHover(v)}
                onBlur={() => setHover(null)}
                onClick={() => onChange(value === v ? null : v)}
                // Half a star each: the 44px touch pad reaches up and down only, not over its neighbor.
                className={cn("absolute inset-y-0 w-1/2 rounded-sm after:inset-x-0", v % 2 ? "left-0" : "right-0")}
              />
            ))}
          </span>
        ))}
      </div>
      {/* As wide as its longest words whatever it says: when it grew under a pointer it moved the
          stars away from it, which took the words back, and so on, many times a second. */}
      <span className="grid text-sm whitespace-nowrap text-ink-muted *:[grid-area:1/1]">
        <span>{shown ? formatStars(shown) : NOT_RATED}</span>
        <span aria-hidden="true" className="invisible">{NOT_RATED}</span>
        <span aria-hidden="true" className="invisible">{formatStars(9)}</span>
      </span>
    </div>
  );
}

export function ReviewForm({
  shelfId,
  bookId,
  initial,
  offerRemoveBook = false,
}: {
  shelfId: string;
  bookId: string;
  initial: ReviewValues;
  /** Only for books marked read: "Never read it?" makes no sense for want-to-read or in-progress books. */
  offerRemoveBook?: boolean;
}) {
  const [rating, setRating] = useState(initial.rating);
  const [moods, setMoods] = useState<string[]>(initial.moods);
  const [pace, setPace] = useState<Pace | null>(initial.pace);
  const [hasSaved, setHasSaved] = useState(
    initial.rating != null || !!initial.review || initial.moods.length > 0 || initial.pace != null,
  );
  const { state, pending, form } = useKeptForm<FormState>(saveReviewAction, {}, (_result, fd) =>
    setHasSaved(!!fd.get("rating") || !!String(fd.get("review") ?? "").trim() || fd.getAll("moods").length > 0 || !!fd.get("pace")),
  );

  const onCleared = () => {
    setRating(null);
    setMoods([]);
    setPace(null);
    setHasSaved(false);
    const el = form.ref.current;
    if (el) {
      (el.elements.namedItem("review") as HTMLTextAreaElement).value = "";
      (el.elements.namedItem("spoilers") as HTMLInputElement).checked = false;
    }
  };

  const toggleMood = (m: Mood) =>
    setMoods((cur) => (cur.includes(m) ? cur.filter((x) => x !== m) : cur.length >= MAX_MOODS ? cur : [...cur, m]));

  return (
    <form {...form} className="flex flex-col gap-6">
      <input type="hidden" name="shelfId" value={shelfId} />
      <input type="hidden" name="bookId" value={bookId} />
      <input type="hidden" name="rating" value={rating ?? ""} />
      <input type="hidden" name="pace" value={pace ?? ""} />
      {moods.map((m) => (
        <input key={m} type="hidden" name="moods" value={m} />
      ))}

      <RatingInput value={rating} onChange={setRating} />

      <fieldset className="flex flex-col gap-2">
        <legend className="mb-2 text-sm font-medium text-ink">
          Moods <span className="font-normal text-ink-faint">· up to {MAX_MOODS}</span>
        </legend>
        <div className="flex flex-wrap gap-2">
          {MOODS.map((m) => {
            const on = moods.includes(m);
            return (
              <button
                key={m}
                type="button"
                aria-pressed={on}
                disabled={!on && moods.length >= MAX_MOODS}
                onClick={() => toggleMood(m)}
                className={cn(chip, "disabled:opacity-(--faded)", on ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:border-line-strong hover:text-ink")}
              >
                {m}
              </button>
            );
          })}
        </div>
        <p role="status" className="text-sm text-ink-muted">
          {moods.length >= MAX_MOODS && MOODS_FULL}
        </p>
      </fieldset>

      <fieldset className="flex flex-col gap-2">
        <legend className="mb-2 text-sm font-medium text-ink">Pace</legend>
        <div className="flex gap-2">
          {PACES.map((p) => (
            <button
              key={p}
              type="button"
              aria-pressed={pace === p}
              onClick={() => setPace(pace === p ? null : p)}
              className={cn(chip, pace === p ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:border-line-strong hover:text-ink")}
            >
              {p}
            </button>
          ))}
        </div>
      </fieldset>

      <div className="flex flex-col gap-2">
        <label htmlFor="review" className="text-sm font-medium text-ink">
          Review <span className="font-normal text-ink-faint">· optional</span>
        </label>
        <Textarea id="review" name="review" defaultValue={initial.review ?? ""} maxLength={5000} placeholder="What stayed with you?" />
        <label className="flex items-center gap-2 text-sm text-ink-muted">
          <input type="checkbox" name="spoilers" defaultChecked={initial.review_has_spoilers} className="size-5 shrink-0 accent-accent" />
          Contains spoilers (friends tap to reveal)
        </label>
      </div>

      <div className="flex items-center gap-3">
        <Button type="submit" disabled={pending}>
          {pending ? "Saving…" : "Save review"}
        </Button>
        {state.ok && <span className="text-sm text-success">{state.ok}</span>}
        {state.error && <span className="text-sm text-danger">{state.error}</span>}
      </div>
      {hasSaved && <RemoveReview shelfId={shelfId} bookId={bookId} offerRemoveBook={offerRemoveBook} onCleared={onCleared} />}
    </form>
  );
}

/**
 * "Remove rating and review", with a confirm step. The confirm also offers removing the
 * whole book, for the reader who rated something they never read.
 */
function RemoveReview({
  shelfId,
  bookId,
  offerRemoveBook,
  onCleared,
}: {
  shelfId: string;
  bookId: string;
  offerRemoveBook: boolean;
  onCleared: () => void;
}) {
  const [confirming, setConfirming] = useState(false);
  const [pending, start] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const ids = () => {
    const fd = new FormData();
    fd.set("shelfId", shelfId);
    fd.set("bookId", bookId);
    return fd;
  };
  const clear = () =>
    start(async () => {
      const res = await clearReviewAction(ids());
      if (res.error) setError(res.error);
      else {
        setConfirming(false);
        onCleared();
      }
    });
  const removeBook = () => start(async () => void (await save(() => removeFromShelfAction(ids()))));

  if (!confirming) {
    return (
      <div className="border-t border-line pt-4">
        <button type="button" onClick={() => setConfirming(true)} className="text-sm font-medium text-danger hover:underline">
          Remove rating and review
        </button>
      </div>
    );
  }
  return (
    <div role="alertdialog" aria-label="Remove rating and review" className="flex flex-col gap-3 rounded-xl border border-line bg-surface-sunken p-4">
      <p className="text-sm text-ink">Remove your rating, moods, pace and review for this book? The book stays in your library.</p>
      <div className="flex flex-wrap items-center gap-2">
        <Button type="button" size="sm" variant="danger" disabled={pending} onClick={clear}>
          {pending ? "Removing…" : "Remove rating and review"}
        </Button>
        <Button type="button" size="sm" variant="ghost" disabled={pending} onClick={() => setConfirming(false)}>
          Cancel
        </Button>
      </div>
      {offerRemoveBook && (
        <p className="text-sm text-ink-muted">
          Never read it?{" "}
          <button type="button" disabled={pending} onClick={removeBook} className="font-medium text-danger hover:underline">
            Remove the book from your library
          </button>{" "}
          instead. Its progress history goes too.
        </p>
      )}
      {error && <span className="text-sm text-danger">{error}</span>}
    </div>
  );
}
