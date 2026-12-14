"use client";

import { useActionState } from "react";
import { setDailyGoalAction, type GoalState } from "@/app/(app)/stats/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { DAILY_GOAL_MAX, DAILY_GOAL_MIN } from "@/domain/rings";

/** "Daily goal: [20] pages" with a save button, under the rings. */
export function DailyGoalForm({ current }: { current: number }) {
  const [state, action, pending] = useActionState<GoalState, FormData>(setDailyGoalAction, {});
  return (
    <form action={action} className="flex flex-col gap-1.5">
      <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
        <label htmlFor="daily-goal">Daily goal</label>
        <Input
          id="daily-goal"
          name="pages"
          type="number"
          inputMode="numeric"
          min={DAILY_GOAL_MIN}
          max={DAILY_GOAL_MAX}
          defaultValue={current}
          className="w-20"
        />
        <span>pages (listening counts as the pages you heard)</span>
        <Button type="submit" size="sm" variant="secondary" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
      </div>
      {state.error && <p className="text-sm text-danger">{state.error}</p>}
      {state.ok && <p className="text-sm text-success">Saved.</p>}
    </form>
  );
}
