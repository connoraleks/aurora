"use client";

import { useActionState, useState } from "react";
import { setGoalAction, type GoalState } from "@/app/(app)/stats/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { GOAL_LIMITS, GOAL_UNITS, describeGoalPace, goalCount, type GoalUnit, type YearGoal } from "@/domain/stats";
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
  hours: "Hours you listen to audiobooks.",
};

/** "[12] [books v] in 2027 [Set goal]": the year's goal in books, pages or hours. */
export function GoalForm({
  year,
  current,
  onDone,
}: {
  year: number;
  current: { unit: GoalUnit; target: number } | null;
  onDone?: () => void;
}) {
  const [state, action, pending] = useActionState<GoalState, FormData>(async (prev, form) => {
    const next = await setGoalAction(prev, form);
    if (next.ok) onDone?.();
    return next;
  }, {});
  const [unit, setUnit] = useState<GoalUnit>(current?.unit ?? "books");
  const [target, setTarget] = useState(String(current?.target ?? GOAL_LIMITS.books.suggest));
  // Until the number is typed in, switching the unit suggests a number that suits it.
  const [typed, setTyped] = useState(false);
  const hint = UNIT_HINT[unit];
  return (
    <form action={action} className="flex flex-col gap-2">
      <input type="hidden" name="year" value={year} />
      <div className="flex flex-wrap items-center gap-2">
        <div className="flex items-center gap-2 text-sm whitespace-nowrap text-ink-muted">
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
          in {year}
        </div>
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : current ? "Update" : "Set goal"}
        </Button>
      </div>
      {hint && <p className="text-sm text-ink-faint">{hint}</p>}
      {state.error && <p className="text-sm text-danger">{state.error}</p>}
    </form>
  );
}

/** The year's goal with a ring and pace, or a prompt to set one. */
export function ReadingGoal({
  year,
  pace,
  compact = false,
}: {
  year: number;
  pace: YearGoal | null;
  compact?: boolean;
}) {
  const [editing, setEditing] = useState(false);

  if (!pace || editing) {
    return (
      <div className="flex flex-col gap-3">
        {!pace && (
          <p className="text-sm text-ink-muted">
            Set a goal for {year} in books, pages or hours. Friends and clubmates can cheer you on.
          </p>
        )}
        <GoalForm year={year} current={pace ? { unit: pace.unit, target: pace.target } : null} onDone={() => setEditing(false)} />
        {editing && (
          <button
            type="button"
            onClick={() => setEditing(false)}
            className="self-start text-sm text-ink-faint hover:text-ink"
          >
            Cancel
          </button>
        )}
      </div>
    );
  }

  return (
    <div className={cn("flex items-center gap-5", compact && "gap-4")}>
      <GoalRing percent={pace.percent} size={compact ? 72 : 96}>
        {pace.unit === "books" ? (
          <>
            <span className="font-display text-xl leading-none font-semibold text-ink tabular-nums">{pace.finished}</span>
            <span className="text-[11px] text-ink-faint">of {pace.target}</span>
          </>
        ) : (
          // Pages and hours run to thousands: the ring says how far along, the line beside it says how many.
          <span className="font-display text-xl leading-none font-semibold text-ink tabular-nums">{pace.percent}%</span>
        )}
      </GoalRing>
      <div className="flex min-w-0 flex-col gap-1">
        <p className="font-medium text-ink">
          {goalCount(pace)} in {year}
        </p>
        <p
          className={cn(
            "text-sm",
            pace.status === "behind" ? "text-warning" : pace.status === "on_track" ? "text-ink-muted" : "text-success",
          )}
        >
          {describeGoalPace(pace)}
        </p>
        <button
          type="button"
          onClick={() => setEditing(true)}
          className="self-start text-sm text-ink-faint hover:text-ink"
        >
          Change goal
        </button>
      </div>
    </div>
  );
}
