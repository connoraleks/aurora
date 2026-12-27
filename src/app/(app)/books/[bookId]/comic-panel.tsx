"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { localToday } from "@/domain/days";
import { catchUpSeriesAction, type FormState } from "../actions";

const selectClass = "h-10 rounded-xl border border-line bg-surface-sunken px-3 text-[15px] text-ink";

/**
 * Catching up on a run: mark every issue of this comic's series up to a number read in one
 * go, instead of adding them one by one. They go in as past reads (no reading time).
 */
export function CatchUpForm({ bookId, defaultThrough }: { bookId: string; defaultThrough: number | null }) {
  const [state, action, pending] = useActionState<FormState, FormData>(catchUpSeriesAction, {});
  const [when, setWhen] = useState("earlier");
  const [today] = useState(() => localToday());
  return (
    <form action={action} className="flex flex-col gap-2">
      <input type="hidden" name="bookId" value={bookId} />
      <label className="flex flex-wrap items-center gap-2 text-sm">
        Mark issues #1 to #
        <Input
          name="through"
          type="number"
          inputMode="decimal"
          min={0}
          max={9999}
          step="any"
          required
          defaultValue={defaultThrough ?? ""}
          className="h-10 w-24"
          aria-label="Up to issue number"
        />
        read
      </label>
      <div className="flex flex-wrap items-center gap-2">
        <select name="finishedWhen" value={when} onChange={(e) => setWhen(e.target.value)} className={selectClass} aria-label="When">
          <option value="earlier">A while ago</option>
          <option value="date">On a date…</option>
        </select>
        {when === "date" && <Input type="date" name="finishedOn" max={today} required aria-label="Read on" className="h-10 w-44" />}
        <Button type="submit" size="sm" variant="secondary" disabled={pending}>
          {pending ? "Marking…" : "Mark read"}
        </Button>
      </div>
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && <p className="text-sm text-ink-muted">{state.ok}</p>}
    </form>
  );
}
