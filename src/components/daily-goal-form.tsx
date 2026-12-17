"use client";

import { useActionState } from "react";
import { setDailyGoalAction, type GoalState } from "@/app/(app)/stats/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { DAILY_GOAL_MAX, DAILY_GOAL_MIN, WEEK_DAYS_MAX, WEEK_DAYS_MIN } from "@/domain/rings";

const selectClass =
  "h-10 rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink transition-colors focus:border-focus";

/** "Daily goal: [20] pages" and "Reading days a week: [5]" with a save button, under the rings. */
export function DailyGoalForm({ current, weekDays }: { current: number; weekDays: number }) {
  const [state, action, pending] = useActionState<GoalState, FormData>(setDailyGoalAction, {});
  return (
    <form action={action} className="flex flex-col gap-2">
      <div className="flex flex-wrap items-center gap-x-5 gap-y-2 text-sm whitespace-nowrap text-ink-muted">
        <div className="flex items-center gap-2">
          <label htmlFor="daily-goal">Daily goal</label>
          <Input
            id="daily-goal"
            name="pages"
            type="number"
            inputMode="numeric"
            min={DAILY_GOAL_MIN}
            max={DAILY_GOAL_MAX}
            defaultValue={current}
            style={{ width: "5.5rem" }}
          />
          <span>pages</span>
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
      <p className="text-sm text-ink-faint">Listening counts as the pages you heard. The week ring closes when you read on that many days.</p>
      {state.error && <p className="text-sm text-danger">{state.error}</p>}
      {state.ok && <p className="text-sm text-success">Saved.</p>}
    </form>
  );
}
