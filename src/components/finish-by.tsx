"use client";

import Link from "next/link";
import { useActionState, useState } from "react";
import { setFinishByAction, type FinishState } from "@/app/(app)/goals/actions";
import { BookCover } from "@/components/ui/book-cover";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { ProgressBar } from "@/components/ui/progress";
import {
  finishByLabel,
  finishPlan,
  latestFinishBy,
  planLine,
  type DailyAverage,
  type FinishGoal,
  type PlanCopy,
} from "@/domain/finish-by";
import { addDays } from "@/domain/stats";
import { cn } from "@/lib/cn";

const quietLink = "tap-target self-start text-sm text-ink-faint hover:text-ink";
const selectClass =
  "h-10 w-full rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink transition-colors focus:border-focus";

/**
 * "Finish by [day]", with what that takes a day worked out as you pick, and whether it fits how
 * much you read now. Used on the Goals page and in a book's More list.
 */
export function FinishByForm({
  shelfId,
  bookId,
  copy,
  goal,
  today,
  average,
  onDone,
}: {
  shelfId: string;
  bookId: string;
  copy: PlanCopy;
  /** The reader's own date, if they set one. */
  goal: Pick<FinishGoal, "finishBy" | "remind"> | null;
  today: string;
  average: DailyAverage | null;
  onDone?: () => void;
}) {
  const [state, action, pending] = useActionState<FinishState, FormData>(async (prev, form) => {
    const next = await setFinishByAction(prev, form);
    if (next.ok) onDone?.();
    return next;
  }, {});
  const [day, setDay] = useState(goal?.finishBy ?? addDays(today, 14));
  const plan = day ? finishPlan(copy, day, today, average) : null;
  return (
    // React resets a form once its action is done, which would put the date back.
    <form action={action} onReset={(e) => e.preventDefault()} className="flex flex-col gap-3">
      <input type="hidden" name="shelfId" value={shelfId} />
      <input type="hidden" name="bookId" value={bookId} />
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2 text-sm text-ink">
        <label htmlFor={`finish-${shelfId}`} className="font-medium">
          Finish by
        </label>
        <Input
          id={`finish-${shelfId}`}
          name="finishBy"
          type="date"
          required
          min={today}
          max={latestFinishBy(today)}
          value={day}
          onChange={(e) => setDay(e.target.value)}
          style={{ width: "11rem" }}
        />
      </div>
      {plan && (
        <div aria-live="polite">
          <p className="font-display text-2xl leading-tight font-semibold text-ink">{plan.perDayText}</p>
          {plan.paceNote && <p className={cn("text-sm", plan.fits ? "text-success" : "text-ink-muted")}>{plan.paceNote}</p>}
        </div>
      )}
      <label className="flex min-h-11 items-center gap-2.5 text-sm text-ink">
        <input type="checkbox" name="remind" defaultChecked={goal?.remind ?? true} className="size-5 shrink-0 accent-accent" />
        Remind me if I fall behind
      </label>
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
        {goal && (
          <button type="submit" name="remove" value="yes" formNoValidate disabled={pending} className="tap-target text-sm text-ink-faint hover:text-ink">
            Remove the date
          </button>
        )}
      </div>
      {state.error && (
        <p role="alert" className="text-sm text-danger">
          {state.error}
        </p>
      )}
    </form>
  );
}

export interface FinishBook {
  userBookId: string;
  bookId: string;
  title: string;
  authors: string[];
  cover: string | null;
  copy: PlanCopy;
}

/** The Goals page's "Finish by" card: each book with its day, and a way to add one. */
export function FinishBooks({
  goals,
  books,
  today,
  average,
}: {
  goals: readonly FinishGoal[];
  /** Everything on the shelf that can have a date, reading now first. */
  books: readonly FinishBook[];
  today: string;
  average: DailyAverage;
}) {
  // The book whose form is open, or "new" while picking one.
  const [open, setOpen] = useState<string | null>(null);
  const dated = goals.flatMap((goal) => {
    const book = books.find((b) => b.userBookId === goal.userBookId);
    return book ? [{ goal, book }] : [];
  });
  const free = books.filter((b) => !goals.some((g) => g.userBookId === b.userBookId && !g.club));
  const [picked, setPicked] = useState<string | null>(null);
  const adding = free.find((b) => b.userBookId === picked) ?? free[0];

  return (
    <div className="flex flex-col gap-5">
      {dated.length === 0 && open !== "new" && (
        <p className="text-sm text-ink-muted">
          {books.length > 0
            ? "Pick a day for a book and see how much to read each day to get there."
            : "Add a book to your library, then pick a day to finish it by."}
        </p>
      )}
      {dated.length > 0 && (
        <ul className="flex flex-col divide-y divide-line">
          {dated.map(({ goal, book }) => (
            <li key={goal.userBookId} className="flex flex-col gap-3 py-4 first:pt-0 last:pb-0">
              <div className="flex items-start gap-3.5">
                <Link href={`/books/${book.bookId}`} aria-hidden tabIndex={-1} className="shrink-0">
                  <BookCover title={book.title} authors={book.authors} src={book.cover} className="w-12" />
                </Link>
                <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                  <Link href={`/books/${book.bookId}`} className="tap-target font-medium text-ink hover:underline">
                    {book.title}
                  </Link>
                  <p className="text-sm text-ink-muted">{finishByLabel(goal, today)}</p>
                  <ProgressBar value={book.copy.percent} label={`${book.title} progress`} />
                  <p className="text-sm text-ink">{planLine(finishPlan(book.copy, goal.finishBy, today, average), goal.finishBy, today)}</p>
                  {open !== goal.userBookId && (
                    <button
                      type="button"
                      onClick={() => setOpen(goal.userBookId)}
                      className={quietLink}
                      aria-label={goal.club ? `Pick your own date for ${book.title}` : `Change the date for ${book.title}`}
                    >
                      {goal.club ? "Pick your own date" : "Change"}
                    </button>
                  )}
                </div>
              </div>
              {open === goal.userBookId && (
                <div className="flex animate-settle-in flex-col gap-3 border-t border-line pt-4">
                  <FinishByForm
                    shelfId={book.userBookId}
                    bookId={book.bookId}
                    copy={book.copy}
                    goal={goal.club ? null : goal}
                    today={today}
                    average={average}
                    onDone={() => setOpen(null)}
                  />
                  <button type="button" onClick={() => setOpen(null)} className={quietLink}>
                    Cancel
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
      {open === "new" && adding ? (
        <div className={cn("flex animate-settle-in flex-col gap-3", dated.length > 0 && "border-t border-line pt-5")}>
          <label className="flex flex-col gap-1.5 text-sm font-medium text-ink">
            Book
            <select value={adding.userBookId} onChange={(e) => setPicked(e.target.value)} className={selectClass}>
              {free.map((b) => (
                <option key={b.userBookId} value={b.userBookId}>
                  {b.title}
                </option>
              ))}
            </select>
          </label>
          <FinishByForm
            key={adding.userBookId}
            shelfId={adding.userBookId}
            bookId={adding.bookId}
            copy={adding.copy}
            goal={null}
            today={today}
            average={average}
            onDone={() => setOpen(null)}
          />
          <button type="button" onClick={() => setOpen(null)} className={quietLink}>
            Cancel
          </button>
        </div>
      ) : (
        free.length > 0 && (
          <Button type="button" size="sm" variant="secondary" className="self-start" onClick={() => setOpen("new")}>
            Pick a book
          </Button>
        )
      )}
    </div>
  );
}
