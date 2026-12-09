import type { ReactNode } from "react";
import { cn } from "@/lib/cn";
import { dayEffort, formatCount, formatHours, type DayActivity, type HeatmapCell } from "@/domain/stats";

export function StatTile({
  label,
  value,
  hint,
  className,
}: {
  label: string;
  value: ReactNode;
  hint?: ReactNode;
  className?: string;
}) {
  return (
    <div className={cn("flex flex-col gap-1 rounded-lg border border-line bg-surface px-4 py-3 shadow-sm", className)}>
      <span className="text-xs font-semibold tracking-[0.08em] text-ink-faint uppercase">{label}</span>
      <span className="font-display text-2xl font-semibold tracking-tight text-ink tabular-nums">{value}</span>
      {hint && <span className="text-xs text-ink-muted">{hint}</span>}
    </div>
  );
}

/** "40 pages · 1h 5m" — what a day or period amounted to. */
export function describeAmount({ pages, seconds }: { pages: number; seconds: number }): string {
  const parts: string[] = [];
  if (pages > 0) parts.push(`${formatCount(pages)} ${pages === 1 ? "page" : "pages"}`);
  if (seconds > 0) parts.push(`${formatHours(seconds)} listened`);
  return parts.join(" · ") || "Nothing logged";
}

const LEVEL_CLASS = ["bg-surface-sunken", "bg-accent/25", "bg-accent/45", "bg-accent/70", "bg-accent"] as const;

function dateLabel(date: string, opts: Intl.DateTimeFormatOptions) {
  return new Date(`${date}T12:00:00Z`).toLocaleDateString("en-US", { timeZone: "UTC", ...opts });
}

function cellTitle(cell: HeatmapCell): string {
  const when = dateLabel(cell.date, { weekday: "short", month: "short", day: "numeric", year: "numeric" });
  if (!cell.day) return `${when}: nothing logged`;
  const amount =
    cell.day.pages > 0 || cell.day.seconds > 0
      ? describeAmount(cell.day)
      : `${Math.round(cell.day.percent)}% of a book`;
  return `${when}: ${amount}`;
}

/** A year of reading days, GitHub-style. Scrolls sideways on narrow screens. */
export function ActivityHeatmap({ weeks }: { weeks: HeatmapCell[][] }) {
  return (
    <div className="flex flex-col gap-3">
      <div className="overflow-x-auto pb-1">
        <div className="flex w-max gap-[3px]" role="img" aria-label="Reading activity over the last year">
          {weeks.map((week) => (
            <div key={week[0].date} className="flex flex-col gap-[3px]">
              {week.map((cell) => (
                <span
                  key={cell.date}
                  title={cell.future ? undefined : cellTitle(cell)}
                  className={cn("size-3 rounded-[3px]", cell.future ? "bg-transparent" : LEVEL_CLASS[cell.level])}
                />
              ))}
            </div>
          ))}
        </div>
      </div>
      <div className="flex items-center justify-end gap-1.5 text-xs text-ink-faint">
        <span>Less</span>
        {LEVEL_CLASS.map((c) => (
          <span key={c} className={cn("size-3 rounded-[3px]", c)} />
        ))}
        <span>More</span>
      </div>
    </div>
  );
}

/** Seven small bars for the last week. */
export function WeekBars({ days, today }: { days: DayActivity[]; today: string }) {
  const max = Math.max(1, ...days.map((d) => dayEffort(d)));
  return (
    <ul className="grid h-32 grid-cols-7 items-end gap-2" aria-label="Reading over the last 7 days">
      {days.map((d) => {
        const effort = dayEffort(d);
        return (
          <li key={d.date} className="flex h-full flex-col items-center justify-end gap-1.5" title={describeAmount(d)}>
            <span
              className={cn("w-full max-w-8 rounded-t-md", effort > 0 ? "bg-aurora" : "bg-surface-sunken")}
              style={{ height: `${effort > 0 ? Math.max(8, (effort / max) * 100) : 4}%` }}
            />
            <span className={cn("text-xs", d.date === today ? "font-semibold text-ink" : "text-ink-faint")}>
              {dateLabel(d.date, { weekday: "narrow" })}
            </span>
            <span className="sr-only">{describeAmount(d)}</span>
          </li>
        );
      })}
    </ul>
  );
}

const MONTHS = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"];

/** Books finished per month this year. */
export function MonthBars({ counts, currentMonth }: { counts: number[]; currentMonth: number }) {
  const max = Math.max(1, ...counts);
  return (
    <ul className="grid h-28 grid-cols-12 items-end gap-1.5" aria-label="Books finished each month">
      {counts.map((n, i) => (
        <li key={i} className="flex h-full flex-col items-center justify-end gap-1">
          {n > 0 && <span className="text-[10px] text-ink-muted tabular-nums">{n}</span>}
          <span
            className={cn(
              "w-full rounded-t-sm",
              n > 0 ? "bg-accent" : "bg-surface-sunken",
              i > currentMonth && "opacity-40",
            )}
            style={{ height: `${n > 0 ? Math.max(10, (n / max) * 100) : 4}%` }}
          />
          <span className={cn("text-[10px]", i === currentMonth ? "font-semibold text-ink" : "text-ink-faint")}>
            {MONTHS[i]}
          </span>
          <span className="sr-only">{`${n} finished`}</span>
        </li>
      ))}
    </ul>
  );
}

/** "🔥 5-day streak" style line, without the emoji. */
export function streakText(current: number, atRisk: boolean): string {
  if (current === 0) return "Log some reading today to start a streak.";
  const days = `${current}-day streak`;
  return atRisk ? `${days}. Read today to keep it going.` : `${days}. Nice.`;
}
