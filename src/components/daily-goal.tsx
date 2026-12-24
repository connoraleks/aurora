"use client";

import { useState } from "react";
import { DailyGoalForm } from "@/components/daily-goal-form";
import { GoalRing } from "@/components/reading-goal";
import { describeToday, describeWeek, type DailyGoalUnit, type Ring } from "@/domain/rings";
import { readOnDay, type DayActivity } from "@/domain/stats";
import { cn } from "@/lib/cn";

const letter = (date: string) =>
  new Date(`${date}T12:00:00Z`).toLocaleDateString("en-US", { timeZone: "UTC", weekday: "narrow" });

/**
 * Today's goal and the reading days of the past week, with the form that changes both behind
 * "Change goal". The numbers are the daily rings' (src/domain/rings.ts), so they always agree.
 */
export function DailyGoal({
  rings,
  days,
  pages,
  unit,
  minutes,
  weekDays,
}: {
  rings: readonly Ring[];
  /** The last 7 days, oldest first. */
  days: readonly DayActivity[];
  pages: number;
  unit: DailyGoalUnit;
  minutes: number;
  weekDays: number;
}) {
  const [editing, setEditing] = useState(false);
  const today = rings.find((r) => r.key === "today");
  const week = rings.find((r) => r.key === "week");
  return (
    <div className="flex flex-col gap-5">
      {today && (
        <div className="flex items-center gap-5">
          <GoalRing percent={today.fraction * 100} size={72}>
            <span className="font-display text-lg leading-none font-semibold text-ink tabular-nums">{today.value}</span>
          </GoalRing>
          <div className="flex min-w-0 flex-col gap-1">
            <p className="font-medium text-ink">{today.caption} today</p>
            <p className={cn("text-sm", today.closed ? "text-success" : "text-ink-muted")}>{describeToday(today)}</p>
          </div>
        </div>
      )}
      {week && (
        <div className="flex flex-col gap-3 border-t border-line pt-5">
          <div className="flex flex-wrap items-baseline justify-between gap-x-3">
            <p className="font-medium text-ink">{describeWeek(week)}</p>
            {week.closed && <p className="text-sm font-medium text-success">Done</p>}
          </div>
          <div role="img" aria-label={`Read on ${week.value} of the last 7 days`} className="grid grid-cols-7">
            {days.map((day) => (
              <span key={day.date} className="flex flex-col items-center gap-1.5 text-xs text-ink-muted">
                <span className={cn("size-5 rounded-full", readOnDay(day) ? "bg-success" : "border-2 border-field-edge")} />
                {letter(day.date)}
              </span>
            ))}
          </div>
        </div>
      )}
      {editing ? (
        <div className="flex flex-col gap-3 border-t border-line pt-5">
          <DailyGoalForm current={pages} weekDays={weekDays} unit={unit} minutes={minutes} onDone={() => setEditing(false)} />
          <button type="button" onClick={() => setEditing(false)} className="tap-target self-start text-sm text-ink-faint hover:text-ink">
            Cancel
          </button>
        </div>
      ) : (
        <button type="button" onClick={() => setEditing(true)} className="tap-target self-start text-sm text-ink-faint hover:text-ink">
          Change goal
        </button>
      )}
    </div>
  );
}
