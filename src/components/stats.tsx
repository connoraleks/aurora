import Link from "next/link";
import type { CSSProperties, ReactNode } from "react";
import { cn } from "@/lib/cn";
import { dayEffort, describeAmount, shortAmount, type DayActivity, type HeatmapCell } from "@/domain/stats";
import { amountPercent } from "@/domain/progress";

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
    <div className={cn("glass flex flex-col gap-1 rounded-2xl px-5 py-4", className)}>
      <span className="text-xs font-semibold tracking-[0.14em] text-ink-faint uppercase">{label}</span>
      <span className="font-display text-3xl font-semibold tracking-tight text-ink tabular-nums">{value}</span>
      {hint && <span className="text-xs text-ink-muted">{hint}</span>}
    </div>
  );
}

export const LEVEL_CLASS = ["bg-surface-sunken", "bg-accent/25", "bg-accent/45", "bg-accent/70", "bg-accent"] as const;

function dateLabel(date: string, opts: Intl.DateTimeFormatOptions) {
  return new Date(`${date}T12:00:00Z`).toLocaleDateString("en-US", { timeZone: "UTC", ...opts });
}

function cellTitle(cell: HeatmapCell): string {
  const when = dateLabel(cell.date, { weekday: "short", month: "short", day: "numeric", year: "numeric" });
  if (!cell.day) return `${when}: nothing logged`;
  const amount =
    cell.day.pages > 0 || cell.day.seconds > 0
      ? describeAmount(cell.day)
      : `${amountPercent(cell.day.percent)}% of a book`;
  return `${when}: ${amount}`;
}

/**
 * A year of reading days, GitHub-style. Scrolls sideways on narrow screens, and opens there on
 * its newest weeks: the scroller runs right to left, the squares inside it left to right.
 */
export function ActivityHeatmap({ weeks }: { weeks: HeatmapCell[][] }) {
  const readDays = weeks.flat().filter((cell) => cell.day && !cell.future).length;
  return (
    <div className="flex flex-col gap-3">
      {/* Focusable so the keyboard can scroll it sideways on narrow screens. */}
      <div dir="rtl" className="overflow-x-auto pb-1" tabIndex={0} role="group" aria-label="Reading activity, scrolls sideways">
        <div dir="ltr" className="flex w-max min-w-full gap-[3px]" role="img" aria-label={`Reading activity over the last year: ${readDays === 1 ? "1 day" : `${readDays} days`} with reading`}>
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

/**
 * A bar's height, with the aurora gradient spanning the chart's full height so short bars
 * stay purple and only the biggest day reaches the gold. Under a theme the three stops are its
 * accent (--aurora-* in globals.css), like the progress bars and the goal ring.
 */
function barStyle(fraction: number): CSSProperties {
  return {
    height: `${Math.max(6, fraction * 100)}%`,
    minHeight: 6,
    backgroundImage: "linear-gradient(to top, var(--aurora-end, #7b5ea7), var(--aurora-mid, #d9645a) 52%, var(--aurora-start, #e8a44a))",
    backgroundSize: `100% ${100 / Math.max(fraction, 0.01)}%`,
    backgroundPosition: "bottom",
  };
}

/**
 * Seven bars for the last week. Bars keep a fixed width and small corner radius at any
 * card size, any day with reading gets a visible bar, and each bar is labelled with its
 * amount. Today's column is highlighted. With `dayHref`, each day is a link (on Stats, to
 * that day in the reading history).
 */
export function WeekBars({
  days,
  today,
  dayHref,
  className,
}: {
  days: DayActivity[];
  today: string;
  dayHref?: (date: string) => string;
  className?: string;
}) {
  const max = Math.max(1, ...days.map((d) => dayEffort(d)));
  return (
    <ul className={cn("grid h-36 grid-cols-7 gap-1.5", className)} aria-label="Reading over the last 7 days">
      {days.map((d) => {
        const effort = dayEffort(d);
        const isToday = d.date === today;
        const words = `${dateLabel(d.date, { weekday: "long" })}: ${describeAmount(d)}`;
        const column = cn("flex h-full w-full flex-col items-center gap-2 rounded-xl pt-1 pb-1.5", isToday && "bg-surface-sunken/60");
        const bar = (
          <>
            <div className="flex w-full flex-1 flex-col items-center justify-end pt-5">
              <span
                className={cn(
                  "relative w-full max-w-7",
                  effort > 0 ? "rounded-t-md rounded-b-[3px]" : "h-1 rounded-full bg-surface-sunken",
                )}
                style={effort > 0 ? barStyle(effort / max) : undefined}
              >
                {effort > 0 && (
                  <span
                    aria-hidden
                    className={cn(
                      "absolute bottom-full left-1/2 mb-1 -translate-x-1/2 text-[11px] whitespace-nowrap tabular-nums",
                      isToday ? "font-semibold text-ink" : "text-ink-muted",
                    )}
                  >
                    {shortAmount(d)}
                  </span>
                )}
              </span>
            </div>
            <span aria-hidden={dayHref ? true : undefined} className={cn("text-xs", isToday ? "font-semibold text-accent" : "text-ink-faint")}>
              {dateLabel(d.date, { weekday: "narrow" })}
            </span>
            {!dayHref && <span className="sr-only">{words}</span>}
          </>
        );
        return (
          <li key={d.date} className="h-full w-full max-w-13 justify-self-center" title={words}>
            {dayHref ? (
              <Link href={dayHref(d.date)} aria-label={`${words}. Open this day`} className={cn(column, "transition-colors duration-150 hover:bg-surface-sunken")}>
                {bar}
              </Link>
            ) : (
              <div className={column}>{bar}</div>
            )}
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
              "w-full rounded-full",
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

/**
 * "5-day streak. Nice." style line. With no streak, says when you last read (from the
 * last seven days) so it doesn't sound like nothing was logged at all.
 */
export function streakText(current: number, atRisk: boolean, lastSevenDays: DayActivity[] = []): string {
  if (current === 0) {
    const last = lastSevenDays.filter((d) => dayEffort(d) > 0).at(-1);
    if (last) return `Last read ${dateLabel(last.date, { weekday: "long" })}. Read today to start a new streak.`;
    return "Log some reading today to start a streak.";
  }
  const days = `${current}-day streak`;
  return atRisk ? `${days}. Read today to keep it going.` : `${days}. Nice.`;
}
