"use client";

import { useId, useState, useTransition } from "react";
import { removePaceGoalAction, savePaceGoalAction, type FinishState } from "@/app/(app)/goals/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { latestFinishBy, planAmount, type DailyAverage } from "@/domain/finish-by";
import { PACE_MAX, paceProgress, startingUnit, suggestEnd, suggestTarget, weekLabel, type PaceGoal, type PaceUnit, type WeekAverage } from "@/domain/pace-goal";
import { formatCount } from "@/domain/stats";
import { cn } from "@/lib/cn";

const quietLink = "tap-target self-start text-sm text-ink-faint hover:text-ink";

/** The Goals page's "Read a little more" card: an average day of each week, and the goal above it. */
export function ReadMore({
  goal,
  weeks,
  average,
  unit: usual,
  today,
}: {
  goal: PaceGoal | null;
  weeks: readonly WeekAverage[];
  average: DailyAverage;
  /** What their daily goal counts. */
  unit: PaceUnit;
  today: string;
}) {
  const [editing, setEditing] = useState(false);
  const unit = goal?.unit ?? startingUnit(usual, average);
  const now = weeks.at(-1)?.[unit] ?? 0;
  const progress = goal && paceProgress(goal, now, today);
  // A goal that is reached or over makes way for a new one, from what they read now.
  const fresh = !goal || progress?.reached || progress?.over;
  const start = fresh ? average[unit] : goal.from;

  return (
    <div className="flex flex-col gap-5">
      {goal && progress ? (
        <>
          <div>
            <p className="font-medium text-ink">{progress.headline}</p>
            <p className={cn("text-sm", progress.reached ? "text-success" : "text-ink-muted")}>{progress.detail}</p>
          </div>
          <WeekBars weeks={weeks} unit={unit} target={goal.target} today={today} />
        </>
      ) : (
        <p className="text-sm text-ink-muted">
          {start > 0
            ? `You read about ${planAmount(start, unit)} on an average day now. Aim a little higher and watch it climb, week by week.`
            : "Log some reading first. This goal starts from what you read on an average day."}
        </p>
      )}
      {editing ? (
        <div className="flex animate-settle-in flex-col gap-3 border-t border-line pt-5">
          <PaceForm goal={goal} fresh={Boolean(fresh)} start={start} unit={unit} today={today} onDone={() => setEditing(false)} />
          <button type="button" onClick={() => setEditing(false)} className={quietLink}>
            Cancel
          </button>
        </div>
      ) : goal ? (
        <button type="button" onClick={() => setEditing(true)} className={quietLink}>
          {fresh ? "Set a new goal" : "Change goal"}
        </button>
      ) : (
        start > 0 && (
          <Button type="button" size="sm" variant="secondary" className="self-start" onClick={() => setEditing(true)}>
            Set a goal
          </Button>
        )
      )}
    </div>
  );
}

/** One bar a week, the current one in the accent color, with a line at the goal. */
function WeekBars({ weeks, unit, target, today }: { weeks: readonly WeekAverage[]; unit: PaceUnit; target: number; today: string }) {
  const top = Math.max(target, ...weeks.map((w) => w[unit])) || 1;
  const label = weeks.map((w) => `${weekLabel(w.endsOn, today)} ${formatCount(w[unit])}`).join(", ");
  return (
    <div role="img" aria-label={`${unit === "pages" ? "Pages" : "Minutes"} a day by week: ${label}`} className="flex flex-col gap-1.5">
      <div className="relative grid h-28 grid-cols-4 items-end pt-5">
        {weeks.map((week, i) => {
          const last = i === weeks.length - 1;
          const bar = Math.max(3, (week[unit] / top) * 80);
          const line = (target / top) * 80;
          // The number sits just above its bar: the line breaks around it instead of running through.
          const behindNumber = line > bar + 2 && line < bar + 28;
          return (
            <div key={week.endsOn} className="relative flex h-full flex-col items-center justify-end gap-1">
              {(behindNumber ? ["left-0 right-[calc(50%+1.5rem)]", "right-0 left-[calc(50%+1.5rem)]"] : ["inset-x-0"]).map((at) => (
                <span key={at} className={cn("absolute border-t border-dashed border-line-strong", at)} style={{ bottom: `${line}%` }} />
              ))}
              <span className={cn("relative rounded px-1 text-sm font-medium tabular-nums", last ? "text-ink" : "text-ink-muted")}>{formatCount(week[unit])}</span>
              <span className={cn("relative w-9 rounded-lg", last ? "bg-accent" : "bg-line-strong")} style={{ height: `${bar}%` }} />
            </div>
          );
        })}
      </div>
      <div className="grid grid-cols-4 text-center text-xs text-ink-muted">
        {weeks.map((week) => (
          <span key={week.endsOn}>{weekLabel(week.endsOn, today)}</span>
        ))}
      </div>
    </div>
  );
}

function PaceForm({
  goal,
  fresh,
  start,
  unit,
  today,
  onDone,
}: {
  goal: PaceGoal | null;
  /** A new goal, not a change to the one running. */
  fresh: boolean;
  /** Where it starts: an average day now, or when the running goal was set. */
  start: number;
  unit: PaceUnit;
  today: string;
  onDone: () => void;
}) {
  const id = useId();
  const [pending, run] = useTransition();
  const [error, setError] = useState<string>();
  const [target, setTarget] = useState(String(fresh || !goal ? suggestTarget(start, unit) : goal.target));
  const [day, setDay] = useState(fresh || !goal ? suggestEnd(today) : goal.endsOn);
  const act = (action: () => Promise<FinishState>) =>
    run(async () => {
      const result = await action();
      if (result.ok) onDone();
      else setError(result.error);
    });

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        act(() => savePaceGoalAction({ unit, from: start, target: Number(target), endsOn: day }));
      }}
      className="flex flex-col gap-3"
    >
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2 text-sm text-ink">
        <label htmlFor={`${id}-target`} className="font-medium">
          Read
        </label>
        <Input
          id={`${id}-target`}
          type="number"
          inputMode="numeric"
          required
          min={start + 1}
          max={PACE_MAX[unit]}
          value={target}
          onChange={(e) => setTarget(e.target.value)}
          aria-describedby={goal ? `${id}-now` : undefined}
          style={{ width: "5.5rem" }}
        />
        <span>{unit} a day</span>
      </div>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2 text-sm text-ink">
        <label htmlFor={`${id}-day`} className="font-medium">
          By
        </label>
        <Input
          id={`${id}-day`}
          type="date"
          required
          min={today}
          max={latestFinishBy(today)}
          value={day}
          onChange={(e) => setDay(e.target.value)}
          style={{ width: "11rem" }}
        />
      </div>
      {/* A first goal has just been told this, right above the form. */}
      {goal && (
        <p id={`${id}-now`} className="text-sm text-ink-muted">
          {fresh ? `You read about ${formatCount(start)} a day now.` : `You started at ${formatCount(start)} a day.`}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
        {goal && (
          <button type="button" disabled={pending} onClick={() => act(removePaceGoalAction)} className="tap-target text-sm text-ink-faint hover:text-ink">
            Remove the goal
          </button>
        )}
      </div>
      {error && (
        <p role="alert" className="text-sm text-danger">
          {error}
        </p>
      )}
    </form>
  );
}
