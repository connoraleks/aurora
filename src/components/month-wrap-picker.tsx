"use client";

import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { SharePicturePanel } from "@/components/share-picture";
import {
  WRAP_STATS_MAX,
  canToggleWrapStat,
  defaultWrapMonth,
  defaultWrapPicks,
  toggleWrapStat,
  type MonthWrapSummary,
  type WrapStat,
} from "@/domain/month-wrap";
import { shareCardFileName } from "@/domain/share-card-files";
import { cn } from "@/lib/cn";

const selectClass =
  "h-11 rounded-xl border border-field-edge bg-surface-sunken px-3 text-[15px] text-ink transition-colors focus:border-focus";

/**
 * The monthly wrap: pick a month, tick up to four of its numbers, keep or drop the covers, and
 * the picture redraws underneath, ready to share. `months` is newest first and holds only
 * months with something in them.
 */
export function MonthWrapPicker({
  months,
  today,
  timeZone,
}: {
  months: MonthWrapSummary[];
  today: string;
  timeZone: string;
}) {
  const [open, setOpen] = useState(false);
  const [month, setMonth] = useState(() =>
    defaultWrapMonth(
      months.map((m) => m.month),
      today,
    ),
  );
  // What was ticked for each month, so going back to a month finds it as it was left.
  const [picks, setPicks] = useState<Record<string, WrapStat[]>>({});
  const [covers, setCovers] = useState(true);
  const id = useId();
  const summary = months.find((m) => m.month === month) ?? months[0];
  if (!summary) return null;
  const picked = picks[summary.month] ?? defaultWrapPicks(summary.stats.map((s) => s.stat));
  const full = picked.length >= WRAP_STATS_MAX;

  if (!open) {
    return (
      <div>
        <Button size="sm" variant="secondary" onClick={() => setOpen(true)} aria-expanded={false}>
          My month in books
        </Button>
      </div>
    );
  }
  return (
    <div className="grid w-full grid-cols-1 gap-4 lg:grid-cols-[minmax(0,22rem)_minmax(0,1fr)] lg:items-start lg:gap-6">
      <div className="flex flex-col gap-4">
        <div className="flex flex-col gap-1.5">
          <label htmlFor={`${id}-month`} className="text-sm font-medium text-ink">
            Month
          </label>
          <select
            id={`${id}-month`}
            value={summary.month}
            onChange={(e) => setMonth(e.target.value)}
            className={cn(selectClass, "max-w-64")}
          >
            {months.map((m) => (
              <option key={m.month} value={m.month}>
                {m.title}
              </option>
            ))}
          </select>
        </div>
        <fieldset className="flex flex-col gap-1">
          <legend className="mb-1.5 text-sm font-medium text-ink">
            On the picture <span className="font-normal text-ink-muted">(up to {WRAP_STATS_MAX})</span>
          </legend>
          {summary.stats.map((s) => {
            const on = picked.includes(s.stat);
            const locked = !canToggleWrapStat(picked, s.stat);
            return (
              <label
                key={s.stat}
                className={cn(
                  "flex min-h-11 items-center gap-3 rounded-xl px-2 text-[15px] text-ink",
                  locked && !on && "opacity-60",
                )}
              >
                <input
                  type="checkbox"
                  checked={on}
                  disabled={locked}
                  onChange={() => setPicks({ ...picks, [summary.month]: toggleWrapStat(picked, s.stat) })}
                  className="size-5 shrink-0 accent-accent"
                />
                <span className="min-w-0">{s.text}</span>
              </label>
            );
          })}
          {summary.hasCovers && (
            <label className="flex min-h-11 items-center gap-3 rounded-xl px-2 text-[15px] text-ink">
              <input
                type="checkbox"
                role="switch"
                checked={covers}
                onChange={(e) => setCovers(e.target.checked)}
                className="size-5 shrink-0 accent-accent"
              />
              <span className="min-w-0">The month&apos;s covers</span>
            </label>
          )}
          <p className="px-2 text-xs text-ink-faint" aria-live="polite">
            {full
              ? "That's a full picture. Untick one to swap in another."
              : summary.stats.some((s) => s.stat === "books")
                ? "Imported books count as finished. Pages, time and days come from what you logged."
                : "Pages, time and days come from what you logged."}
          </p>
        </fieldset>
      </div>
      <SharePicturePanel
        request={{
          endpoint: "/api/v1/share-card",
          payload: {
            kind: "month",
            month: summary.month,
            tz: timeZone,
            show: picked,
            covers: covers && summary.hasCovers,
          },
          linkPath: "/",
          fileName: shareCardFileName("month", summary.title),
          alt: `Your reading in ${summary.title} on a picture to share`,
        }}
        onDone={() => setOpen(false)}
      />
    </div>
  );
}
