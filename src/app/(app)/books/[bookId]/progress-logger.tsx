"use client";

import { useActionState, useState } from "react";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input, Textarea } from "@/components/ui/field";
import { toClock, type ProgressMode, type ReadingFormat } from "@/domain/progress";
import { preferredProgressMode, type UserSettings } from "@/domain/settings";
import { cn } from "@/lib/cn";
import type { ShelfEntry } from "@/lib/data";
import { logProgressAction, type FormState } from "../actions";

const FORMATS: { value: ReadingFormat; label: string }[] = [
  { value: "physical", label: "Paper" },
  { value: "ebook", label: "Ebook" },
  { value: "audiobook", label: "Audiobook" },
];

const MODES_FOR: Record<ReadingFormat, { value: ProgressMode; label: string }[]> = {
  physical: [
    { value: "page", label: "Page" },
    { value: "percent", label: "Percent" },
  ],
  ebook: [
    { value: "percent", label: "Percent" },
    { value: "page", label: "Page" },
  ],
  audiobook: [
    { value: "left", label: "Time left" },
    { value: "time", label: "Time listened" },
    { value: "percent", label: "Percent" },
  ],
};

function Segmented<T extends string>({
  label,
  value,
  options,
  onChange,
}: {
  label: string;
  value: T;
  options: { value: T; label: string }[];
  onChange: (value: T) => void;
}) {
  return (
    <div role="radiogroup" aria-label={label} className="inline-flex rounded-md border border-line bg-surface-sunken p-0.5">
      {options.map((o) => (
        <button
          key={o.value}
          type="button"
          role="radio"
          aria-checked={value === o.value}
          onClick={() => onChange(o.value)}
          className={cn(
            "rounded px-3 py-1.5 text-sm font-medium transition-colors",
            value === o.value ? "bg-surface text-ink shadow-sm" : "text-ink-muted hover:text-ink",
          )}
        >
          {o.label}
        </button>
      ))}
    </div>
  );
}

export function ProgressLogger({
  shelf,
  bookPageCount,
  progressUnit = "page",
}: {
  shelf: ShelfEntry;
  bookPageCount: number | null;
  /** The reader's "log progress in" setting. */
  progressUnit?: UserSettings["progress_unit"];
}) {
  const [format, setFormat] = useState<ReadingFormat>(shelf.format ?? "physical");
  const [mode, setMode] = useState<ProgressMode>(preferredProgressMode(shelf.format, progressUnit));
  const [state, action, pending] = useActionState<FormState, FormData>(logProgressAction, {});

  function pickFormat(next: ReadingFormat) {
    setFormat(next);
    setMode(preferredProgressMode(next, progressUnit));
  }

  const totalPages = shelf.total_pages ?? bookPageCount;

  return (
    <form action={action} className="flex flex-col gap-4">
      <input type="hidden" name="shelfId" value={shelf.id} />
      <input type="hidden" name="bookId" value={shelf.book_id} />
      <input type="hidden" name="format" value={format} />
      <input type="hidden" name="mode" value={mode} />

      <div className="flex flex-wrap items-center gap-3">
        <Segmented label="Format" value={format} options={FORMATS} onChange={pickFormat} />
        <Segmented label="Log by" value={mode} options={MODES_FOR[format]} onChange={setMode} />
      </div>

      {mode === "page" && (
        <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
          <label htmlFor="position">Page</label>
          <Input id="position" name="position" inputMode="numeric" required className="w-24" key={`p-${format}`} />
          <label htmlFor="total">of</label>
          <Input id="total" name="total" inputMode="numeric" required className="w-24" defaultValue={totalPages ?? ""} />
          <span>pages in your copy</span>
        </div>
      )}
      {mode === "percent" && (
        <div className="flex items-center gap-2 text-sm text-ink-muted">
          <label htmlFor="position" className="sr-only">
            Percent read
          </label>
          <Input
            id="position"
            name="position"
            inputMode="decimal"
            required
            className="w-24"
            defaultValue={Math.floor(shelf.progress_percent) || ""}
            key={`pct-${format}`}
          />
          <span>%</span>
        </div>
      )}
      {mode === "time" && (
        <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
          <label htmlFor="position">At</label>
          <Input id="position" name="position" required placeholder="4:30" className="w-28" />
          <label htmlFor="total">of</label>
          <Input
            id="total"
            name="total"
            required
            placeholder="10:05"
            className="w-28"
            defaultValue={shelf.total_seconds ? toClock(shelf.total_seconds) : ""}
          />
          <span>h:mm, or 4h 30m</span>
        </div>
      )}

      {mode === "left" && (
        <div className="flex flex-col gap-2">
          <div className="flex flex-wrap items-center gap-2 text-sm text-ink-muted">
            <Input id="position" name="position" required placeholder="6:12" className="w-28" aria-label="Time left" />
            <label htmlFor="position">left of</label>
            <Input
              id="total"
              name="total"
              required
              placeholder="10:05"
              className="w-28"
              aria-label="Audiobook length"
              defaultValue={shelf.total_seconds ? toClock(shelf.total_seconds) : ""}
            />
            <span>h:mm, or 6h 12m</span>
          </div>
          <p className="text-xs text-ink-muted">
            Only seeing the chapter in Audible? In the player, tap ⋯ then Player settings and set the progress bar to the
            whole title to see the book&apos;s time left. Use the time left at normal (1×) speed.
          </p>
        </div>
      )}

      <details>
        <summary className="cursor-pointer text-sm text-ink-muted">Add a note</summary>
        <Textarea name="note" maxLength={1000} className="mt-2" placeholder="A thought for your reading log. Friends and clubmates can see it." />
      </details>

      {state.error && <Alert tone="danger">{state.error}</Alert>}
      {state.ok && !pending && <Alert tone="success">{state.ok}</Alert>}

      <div>
        <Button type="submit" disabled={pending}>
          {pending ? "Saving…" : "Log progress"}
        </Button>
      </div>
    </form>
  );
}
