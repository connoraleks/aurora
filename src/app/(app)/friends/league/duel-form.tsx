"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { DUEL_LENGTHS, DUEL_METRICS, type DuelMetric } from "@/domain/competition";
import { cn } from "@/lib/cn";
import { createDuelAction, type DuelFormState } from "./actions";

const METRICS: DuelMetric[] = ["pages", "days", "finish"];
const selectClass = "h-10 w-full rounded-xl border border-line bg-surface px-3 text-base text-ink";

function Pills<T extends string | number>({
  name,
  label,
  value,
  options,
  onChange,
}: {
  name: string;
  label: string;
  value: T;
  options: readonly { value: T; label: string }[];
  onChange: (value: T) => void;
}) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="mb-2 text-sm font-medium text-ink">{label}</legend>
      <input type="hidden" name={name} value={value} />
      <div role="radiogroup" aria-label={label} className="flex flex-wrap gap-2">
        {options.map((o) => (
          <button
            key={o.value}
            type="button"
            role="radio"
            aria-checked={value === o.value}
            onClick={() => onChange(o.value)}
            className={cn(
              "rounded-full border px-3.5 py-1.5 text-sm font-medium transition-colors",
              value === o.value ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:text-ink",
            )}
          >
            {o.label}
          </button>
        ))}
      </div>
    </fieldset>
  );
}

/** Challenge a friend: who, what it's about, and how long (or which book). */
export function DuelForm({
  friends,
  books,
  challenge,
}: {
  friends: { id: string; display_name: string }[];
  /** Books from your library you haven't finished, for a race to the end. */
  books: { id: string; title: string }[];
  /** A friend to start with (from their profile's "Challenge to a duel"). */
  challenge?: string;
}) {
  const [state, action] = useActionState<DuelFormState, FormData>(createDuelAction, {});
  const [metric, setMetric] = useState<DuelMetric>("pages");
  const [length, setLength] = useState<number>(7);

  if (friends.length === 0) {
    return <p className="text-sm text-ink-muted">Add a friend first, then you can challenge them here.</p>;
  }
  return (
    <form action={action} className="flex flex-col gap-5">
      <label className="flex flex-col gap-2">
        <span className="text-sm font-medium text-ink">Friend</span>
        <select name="opponentId" defaultValue={friends.some((f) => f.id === challenge) ? challenge : friends[0].id} className={selectClass}>
          {friends.map((f) => (
            <option key={f.id} value={f.id}>
              {f.display_name}
            </option>
          ))}
        </select>
      </label>
      <div className="flex flex-col gap-2">
        <Pills name="metric" label="What decides it" value={metric} onChange={setMetric} options={METRICS.map((m) => ({ value: m, label: DUEL_METRICS[m].label }))} />
        <p className="text-sm text-ink-muted">{DUEL_METRICS[metric].hint}</p>
      </div>
      {metric === "finish" ? (
        <label className="flex flex-col gap-2">
          <span className="text-sm font-medium text-ink">Book</span>
          {books.length === 0 ? (
            <span className="text-sm text-ink-muted">Add the book to your library first, then pick it here.</span>
          ) : (
            <select name="bookId" className={selectClass}>
              {books.map((b) => (
                <option key={b.id} value={b.id}>
                  {b.title}
                </option>
              ))}
            </select>
          )}
        </label>
      ) : (
        <Pills
          name="lengthDays"
          label="How long"
          value={length}
          onChange={setLength}
          options={DUEL_LENGTHS.map((d) => ({ value: d, label: d === 7 ? "One week" : "Two weeks" }))}
        />
      )}
      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.done && <Alert tone="success">Challenge sent. The clock starts when they accept.</Alert>}
      <Button type="submit" className="self-start">
        Send challenge
      </Button>
    </form>
  );
}
