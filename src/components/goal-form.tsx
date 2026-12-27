"use client";

import { useState, useTransition, type ComponentProps, type ReactNode } from "react";
import type { FinishState } from "@/app/(app)/goals/actions";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Input } from "@/components/ui/field";
import { latestFinishBy } from "@/domain/finish-by";

/** What the Goals page's forms share: the day to be done by, and Save with a quiet way to take the goal away. */

/** The day a goal is for: from today to as far ahead as a goal can be. */
export function GoalDayRow({
  label,
  id,
  day,
  onDay,
  today,
  ...input
}: { label: ReactNode; id: string; day: string; onDay: (day: string) => void; today: string } & Pick<ComponentProps<"input">, "name" | "required">) {
  return (
    <div className="flex flex-wrap items-center gap-x-3 gap-y-2 text-sm text-ink">
      <label htmlFor={id} className="font-medium">
        {label}
      </label>
      <Input id={id} type="date" min={today} max={latestFinishBy(today)} value={day} onChange={(e) => onDay(e.target.value)} style={{ width: "11rem" }} {...input} />
    </div>
  );
}

/** Save, the quiet button that takes the goal away (`remove`), and why the last try didn't work. */
export function GoalFormEnd({
  pending,
  disabled = false,
  remove,
  error,
}: {
  pending: boolean;
  /** Nothing to save yet. */
  disabled?: boolean;
  /** Left out for a goal that isn't set yet. */
  remove?: ComponentProps<"button"> | false | null;
  error?: string;
}) {
  return (
    <>
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <Button type="submit" size="sm" disabled={pending || disabled}>
          {pending ? "Saving…" : "Save"}
        </Button>
        {remove && <button type="button" disabled={pending} className="tap-target text-sm text-ink-faint hover:text-ink" {...remove} />}
      </div>
      {error && <ErrorText>{error}</ErrorText>}
    </>
  );
}

/** Runs a goal's save or removal, then `onDone`, or says why it didn't work. */
export function useGoalSave(onDone: () => void) {
  const [pending, start] = useTransition();
  const [error, setError] = useState<string>();
  const run = (action: () => Promise<FinishState>) =>
    start(async () => {
      const result = await action();
      if (result.ok) onDone();
      else setError(result.error);
    });
  return { pending, error, run };
}
