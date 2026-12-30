"use client";

import { Input } from "@/components/ui/field";

/** Whether they can be saved: a finish on or after the start, or either left open. */
export const datesFit = (startsOn: string, endsOn: string): boolean => !startsOn || !endsOn || endsOn >= startsOn;

/** When a buddy read starts and the day to finish by, and what's wrong with them. The inputs are named for a form that sends them. */
export function StartFinishDates({ startsOn, endsOn, onStart, onFinish }: { startsOn: string; endsOn: string; onStart: (day: string) => void; onFinish: (day: string) => void }) {
  return (
    <>
      <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
        <label className="flex flex-col gap-1.5 text-sm text-ink-muted">
          Start
          <Input type="date" name="startsOn" value={startsOn} onChange={(e) => onStart(e.target.value)} />
        </label>
        <label className="flex flex-col gap-1.5 text-sm text-ink-muted">
          Finish by
          <Input type="date" name="endsOn" value={endsOn} min={startsOn || undefined} onChange={(e) => onFinish(e.target.value)} />
        </label>
      </div>
      {!datesFit(startsOn, endsOn) && <p className="text-sm text-danger">Pick a finish date after the start.</p>}
    </>
  );
}
