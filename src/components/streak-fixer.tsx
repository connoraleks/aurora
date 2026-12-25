"use client";

import { useActionState } from "react";
import { fixStreakDayAction, type FixState } from "@/app/(app)/stats/actions";
import { cn } from "@/lib/cn";
import { fixDayLong, fixDayShort, fixNote, type FixDay, type StreakFix } from "@/domain/streak-fix";

/**
 * The past week as seven days: read (logged), fixed, or missed. A missed day can be marked as
 * read and a fixed one taken back. Fixed days keep the streak going and add nothing else.
 */
export function StreakFixer({ fix }: { fix: StreakFix }) {
  const [state, action, pending] = useActionState<FixState, FormData>(fixStreakDayAction, {});
  return (
    <div className="flex flex-col gap-3">
      <ul aria-label="The past week" className="grid grid-cols-4 gap-2 sm:grid-cols-7">
        {fix.days.map((day) => (
          <li key={day.date}>
            <DayChip day={day} action={action} disabled={pending || (day.state === "missed" && fix.left === 0)} />
          </li>
        ))}
      </ul>
      <p className="text-sm text-ink-muted">{fixNote(fix.left)}</p>
      {state.error && (
        <p role="alert" className="text-sm text-danger">
          {state.error}
        </p>
      )}
    </div>
  );
}

function DayChip({ day, action, disabled }: { day: FixDay; action: (form: FormData) => void; disabled: boolean }) {
  // Short on screen, the whole date for screen readers.
  const label = (
    <span>
      <span aria-hidden>{fixDayShort(day.date)}</span>
      <span className="sr-only">{fixDayLong(day.date)},</span>
    </span>
  );
  const base = "flex min-h-14 w-full flex-col items-center justify-center gap-0.5 rounded-xl border px-2 py-1.5 text-sm";
  if (day.state === "read") {
    return (
      <div className={cn(base, "border-line bg-surface-sunken text-ink-muted")}>
        {label}
        <span className="text-xs font-semibold text-success">
          Read
        </span>
      </div>
    );
  }
  const fixed = day.state === "fixed";
  return (
    <form action={action}>
      <input type="hidden" name="day" value={day.date} />
      <input type="hidden" name="mode" value={fixed ? "off" : "on"} />
      <button
        type="submit"
        disabled={disabled}
        className={cn(
          base,
          fixed ? "border-accent bg-accent-soft text-ink" : "border-dashed border-line-strong text-ink hover:bg-surface-sunken",
          "disabled:cursor-not-allowed disabled:opacity-(--faded)",
        )}
      >
        {label}
        <span className={cn("text-xs font-semibold", fixed ? "text-accent" : "text-ink-muted")}>
          {fixed ? "Fixed · Undo" : "Mark read"}
        </span>
      </button>
    </form>
  );
}
