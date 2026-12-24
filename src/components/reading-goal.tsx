"use client";

import { useActionState, useState } from "react";
import { setGoalAction, type GoalState } from "@/app/(app)/stats/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import {
  GOAL_LIMITS,
  GOAL_UNITS,
  describeGoalPace,
  goalCount,
  goalTargetText,
  goalYearFirst,
  type GoalChoice,
  type GoalUnit,
  type UpcomingGoal,
  type YearGoal,
} from "@/domain/stats";
import { cn } from "@/lib/cn";

/** A ring that fills toward the year's goal. */
export function GoalRing({
  percent,
  size = 88,
  children,
}: {
  percent: number;
  size?: number;
  children?: React.ReactNode;
}) {
  const r = 42;
  const c = 2 * Math.PI * r;
  return (
    <div className="relative shrink-0" style={{ width: size, height: size }}>
      <svg viewBox="0 0 100 100" className="size-full -rotate-90" aria-hidden>
        <defs>
          <linearGradient id="goal-ring" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0%" stopColor="var(--aurora-start)" />
            <stop offset="50%" stopColor="var(--aurora-mid, #d9645a)" />
            <stop offset="100%" stopColor="var(--aurora-end, #7b5ea7)" />
          </linearGradient>
        </defs>
        <circle cx="50" cy="50" r={r} fill="none" strokeWidth="9" className="stroke-surface-sunken" />
        {percent > 0 && (
          <circle
            cx="50"
            cy="50"
            r={r}
            fill="none"
            strokeWidth="9"
            strokeLinecap="round"
            stroke="url(#goal-ring)"
            strokeDasharray={`${(Math.min(100, percent) / 100) * c} ${c}`}
          />
        )}
      </svg>
      <div className="absolute inset-0 grid place-items-center text-center">{children}</div>
    </div>
  );
}

const selectClass =
  "h-10 rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink transition-colors focus:border-focus";

const UNIT_HINT: Record<GoalUnit, string | null> = {
  books: null,
  pages: "Pages you read, plus listening counted as the pages you heard.",
  hours: "Hours you read with the timer or listen to audiobooks.",
};

/**
 * "[12] [books v] in 2027 [Set goal]": the year's goal in books, pages or hours. With
 * `upcoming` (December) the year is a menu too, so one form sets this year's goal and next's.
 */
export function GoalForm({
  year: thisYear,
  current: own,
  upcoming = null,
  onDone,
}: {
  year: number;
  current: GoalChoice | null;
  upcoming?: UpcomingGoal | null;
  onDone?: () => void;
}) {
  const [year, setYear] = useState(goalYearFirst(thisYear, own, upcoming));
  const goalOf = (y: number) => (y === upcoming?.year ? upcoming.goal : own);
  const current = goalOf(year);
  const [unit, setUnit] = useState<GoalUnit>(current?.unit ?? "books");
  const [target, setTarget] = useState(String(current?.target ?? GOAL_LIMITS.books.suggest));
  // Until the number is typed in, switching the unit suggests a number that suits it, and
  // switching the year shows that year's goal.
  const [typed, setTyped] = useState(false);
  const [state, action, pending] = useActionState<GoalState, FormData>(async (prev, form) => {
    const next = await setGoalAction(prev, form);
    if (next.ok) {
      setTyped(false);
      onDone?.();
    }
    return next;
  }, {});
  const hint = UNIT_HINT[unit];
  return (
    // React resets a form once its action is done, which put the menus back to their first choice.
    <form action={action} onReset={(e) => e.preventDefault()} className="flex flex-col gap-2">
      <input type="hidden" name="year" value={year} />
      <div className="flex flex-wrap items-center gap-2">
        <div className="flex flex-wrap items-center gap-2 text-sm whitespace-nowrap text-ink-muted">
          <Input
            name="target"
            type="number"
            inputMode="numeric"
            min={1}
            max={GOAL_LIMITS[unit].max}
            value={target}
            onChange={(e) => {
              setTarget(e.target.value);
              setTyped(true);
            }}
            style={{ width: "6.5rem" }}
            aria-label={`Goal for ${year}`}
          />
          <select
            name="unit"
            value={unit}
            onChange={(e) => {
              const next = e.target.value as GoalUnit;
              setUnit(next);
              if (!typed) setTarget(String(current?.unit === next ? current.target : GOAL_LIMITS[next].suggest));
            }}
            aria-label="Count the goal in"
            className={selectClass}
          >
            {GOAL_UNITS.map((u) => (
              <option key={u} value={u}>
                {u}
              </option>
            ))}
          </select>
          {upcoming ? (
            <div className="flex items-center gap-2">
              in
              <select
                value={year}
                onChange={(e) => {
                  const next = Number(e.target.value);
                  setYear(next);
                  if (typed) return;
                  const goal = goalOf(next);
                  setUnit(goal?.unit ?? "books");
                  setTarget(String(goal?.target ?? GOAL_LIMITS.books.suggest));
                }}
                aria-label="Year"
                className={selectClass}
              >
                <option value={thisYear}>{thisYear}</option>
                <option value={upcoming.year}>{upcoming.year}</option>
              </select>
            </div>
          ) : (
            <>in {year}</>
          )}
        </div>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : current ? "Update" : "Set goal"}
        </Button>
      </div>
      {year === upcoming?.year && <p className="text-sm text-ink-muted">Starts January 1.</p>}
      {hint && <p className="text-sm text-ink-faint">{hint}</p>}
      {state.error && <p className="text-sm text-danger">{state.error}</p>}
    </form>
  );
}

const quietLink = "tap-target self-start text-sm text-ink-faint hover:text-ink";

/**
 * The year's goal with a ring and pace, or a prompt to set one. In December (`upcoming`)
 * next year's goal can be set ahead: it is the one offered when this year has none, and a
 * line under this year's goal otherwise.
 */
export function ReadingGoal({
  year,
  pace,
  upcoming = null,
  compact = false,
  link,
}: {
  year: number;
  pace: YearGoal | null;
  upcoming?: UpcomingGoal | null;
  compact?: boolean;
  /** A way to the Goals page, at the end of the goal's own line (`order-last` puts it under the rest). */
  link?: React.ReactNode;
}) {
  // The year whose form is open, if one is.
  const [editing, setEditing] = useState<number | null>(null);
  const next = upcoming?.goal ?? null;
  const own = pace ? { unit: pace.unit, target: pace.target } : null;

  if (editing !== null) {
    const ahead = editing === upcoming?.year;
    return (
      <div className="flex flex-col gap-3">
        {ahead && <p className="text-sm text-ink-muted">Your {editing} goal starts January 1.</p>}
        <GoalForm
          key={editing}
          year={editing}
          current={ahead ? next : own}
          // Changing this year's goal can switch to next year's in December. A link that names its year opens that
          // year alone: with no goal this year, the switch would start on next year's.
          upcoming={ahead || !pace ? null : upcoming}
          onDone={() => setEditing(null)}
        />
        <button type="button" onClick={() => setEditing(null)} className={quietLink}>
          Cancel
        </button>
      </div>
    );
  }

  if (!pace && upcoming && next) {
    return (
      <div className="flex flex-col gap-1">
        <p className="font-medium text-ink">
          {goalTargetText(next)} in {upcoming.year}
        </p>
        <p className="text-sm text-ink-muted">Your goal is set. It starts January 1.</p>
        <button type="button" onClick={() => setEditing(upcoming.year)} className={quietLink}>
          Change goal
        </button>
        {!compact && (
          <button type="button" onClick={() => setEditing(year)} className={quietLink}>
            Set one for the rest of {year}
          </button>
        )}
        {link && <p className="mt-3">{link}</p>}
      </div>
    );
  }

  if (!pace) {
    // In December there is too little of this year left to plan for: offer next year's goal.
    const goalYear = upcoming?.year ?? year;
    return (
      <div className="flex flex-col gap-3">
        <p className="text-sm text-ink-muted">
          {upcoming
            ? `Set a goal for ${goalYear} in books, pages or hours. It starts January 1, and friends and clubmates can cheer you on.`
            : `Set a goal for ${goalYear} in books, pages or hours. Friends and clubmates can cheer you on.`}
        </p>
        <GoalForm key={goalYear} year={goalYear} current={null} />
        {upcoming && !compact && (
          <button type="button" onClick={() => setEditing(year)} className={quietLink}>
            Set one for the rest of {year} instead
          </button>
        )}
        {link && <p>{link}</p>}
      </div>
    );
  }

  return (
    <div className={cn("flex items-center gap-5", compact && "gap-4")}>
      <GoalRing percent={pace.percent} size={compact ? 72 : 96}>
        {pace.unit === "books" ? (
          // One centered stack: as two grid children the ring's grid split them into two rows, which pushed the
          // number up into the ring itself.
          <div className="flex flex-col items-center gap-0.5">
            <span className="font-display text-xl leading-none font-semibold text-ink tabular-nums">{pace.finished}</span>
            <span className="text-[11px] leading-none text-ink-faint">of {pace.target}</span>
          </div>
        ) : (
          // Pages and hours run to thousands: the ring says how far along, the line beside it says how many.
          <span className="font-display text-xl leading-none font-semibold text-ink tabular-nums">{pace.percent}%</span>
        )}
      </GoalRing>
      <div className="flex min-w-0 flex-1 flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
        <p className="font-medium text-ink">
          {goalCount(pace)} in {year}
        </p>
        {link}
        <p
          className={cn(
            "w-full text-sm",
            pace.status === "behind" ? "text-warning" : pace.status === "on_track" ? "text-ink-muted" : "text-success",
          )}
        >
          {describeGoalPace(pace)}
        </p>
        <div className={cn("flex w-full gap-y-1", compact ? "flex-wrap gap-x-4" : "flex-col")}>
          <button type="button" onClick={() => setEditing(year)} className={quietLink}>
            Change goal
          </button>
          {upcoming && (
            <button type="button" onClick={() => setEditing(upcoming.year)} className={quietLink}>
              {next ? `${upcoming.year} goal: ${goalTargetText(next)}. Change` : `Set your ${upcoming.year} goal`}
            </button>
          )}
        </div>
      </div>
    </div>
  );
}
