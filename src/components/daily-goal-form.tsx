"use client";

import { useActionState, useState } from "react";
import { setDailyGoalAction, type GoalState } from "@/app/(app)/stats/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import {
  DAILY_GOAL_MAX,
  DAILY_GOAL_MIN,
  DAILY_MINUTES_MAX,
  DAILY_MINUTES_MIN,
  WEEK_DAYS_MAX,
  WEEK_DAYS_MIN,
  type DailyGoalUnit,
} from "@/domain/rings";

const selectClass =
  "h-10 rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink transition-colors focus:border-focus";

/**
 * "Daily goal: [20] [pages v]" and "Reading days a week: [5]" with a save button, under the
 * rings. The Today ring counts pages, or minutes read and listened (the reading timer's time).
 */
export function DailyGoalForm({
  current,
  weekDays,
  unit: savedUnit = "pages",
  minutes: savedMinutes = 30,
  onDone,
}: {
  current: number;
  weekDays: number;
  unit?: DailyGoalUnit;
  minutes?: number;
  onDone?: () => void;
}) {
  const [state, action, pending] = useActionState<GoalState, FormData>(async (prev, form) => {
    const next = await setDailyGoalAction(prev, form);
    if (next.ok) onDone?.();
    return next;
  }, {});
  const [unit, setUnit] = useState<DailyGoalUnit>(savedUnit);
  const [pages, setPages] = useState(String(current));
  const [minutes, setMinutes] = useState(String(savedMinutes));
  const inMinutes = unit === "minutes";
  return (
    // React resets a form once its action is done, which put the menus back to their first choice.
    <form action={action} onReset={(e) => e.preventDefault()} className="flex flex-col gap-2">
      {/* The other unit's number rides along, so switching back keeps it. */}
      <input type="hidden" name={inMinutes ? "pages" : "minutes"} value={inMinutes ? pages : minutes} />
      <div className="flex flex-wrap items-center gap-x-5 gap-y-2 text-sm whitespace-nowrap text-ink-muted">
        <div className="flex items-center gap-2">
          <label htmlFor="daily-goal">Daily goal</label>
          <Input
            id="daily-goal"
            name={inMinutes ? "minutes" : "pages"}
            type="number"
            inputMode="numeric"
            min={inMinutes ? DAILY_MINUTES_MIN : DAILY_GOAL_MIN}
            max={inMinutes ? DAILY_MINUTES_MAX : DAILY_GOAL_MAX}
            value={inMinutes ? minutes : pages}
            onChange={(e) => (inMinutes ? setMinutes : setPages)(e.target.value)}
            style={{ width: "5.5rem" }}
          />
          <label htmlFor="daily-goal-unit" className="sr-only">
            Counted in
          </label>
          <select
            id="daily-goal-unit"
            name="unit"
            value={unit}
            onChange={(e) => setUnit(e.target.value === "minutes" ? "minutes" : "pages")}
            className={selectClass}
          >
            <option value="pages">pages</option>
            <option value="minutes">minutes</option>
          </select>
        </div>
        <div className="flex items-center gap-2">
          <label htmlFor="week-days-goal">Reading days a week</label>
          <select id="week-days-goal" name="days" defaultValue={String(weekDays)} className={selectClass}>
            {Array.from({ length: WEEK_DAYS_MAX - WEEK_DAYS_MIN + 1 }, (_, i) => WEEK_DAYS_MIN + i).map((n) => (
              <option key={n} value={n}>
                {n}
              </option>
            ))}
          </select>
        </div>
        <Button type="submit" size="sm" variant="secondary" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
      </div>
      <p className="text-sm text-ink-faint">
        {inMinutes
          ? "Minutes come from the reading timer, time you add to a log, and audiobook time. The week ring closes when you read on that many days."
          : "Listening counts as the pages you heard. The week ring closes when you read on that many days."}
      </p>
      {state.error && <p className="text-sm text-danger">{state.error}</p>}
      {state.ok && <p className="text-sm text-success">Saved.</p>}
    </form>
  );
}
