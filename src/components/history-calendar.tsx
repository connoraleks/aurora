"use client";

import Link from "next/link";
import { useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { LEVEL_CLASS } from "@/components/stats";
import { buttonClasses } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { addDays, type HeatmapCell } from "@/domain/stats";
import { cn } from "@/lib/cn";

export interface CalendarDay {
  /** YYYY-MM-DD */
  date: string;
  level: HeatmapCell["level"];
  /** Marked as read after the fact: an outline instead of a shade. */
  fixed: boolean;
  future: boolean;
  /** "Thursday, December 3: 64 pages", for a screen reader. */
  label: string;
}

const WEEKDAYS = [
  ["M", "Monday"],
  ["T", "Tuesday"],
  ["W", "Wednesday"],
  ["T", "Thursday"],
  ["F", "Friday"],
  ["S", "Saturday"],
  ["S", "Sunday"],
] as const;

/** A round arrow to the month before or after. Outlined, so it lines up by its shape: the last one ends on the card's content edge. */
function Arrow({ href, label, back = false }: { href: string | null; label: string; back?: boolean }) {
  const mark = (
    <svg aria-hidden viewBox="0 0 24 24" className="size-4" fill="none" stroke="currentColor" strokeWidth="2.25" strokeLinecap="round" strokeLinejoin="round">
      <path d={back ? "M15 5l-7 7 7 7" : "M9 5l7 7-7 7"} />
    </svg>
  );
  const classes = "glass grid size-8 shrink-0 place-items-center rounded-full text-ink-muted";
  // No link when there is no month that way: the arrow stays in its place, dimmed.
  if (!href) return <span aria-hidden className={cn(classes, "opacity-40")}>{mark}</span>;
  return (
    <Link href={href} scroll={false} aria-label={label} className={cn(classes, "tap-target transition-colors duration-150 hover:border-line-strong hover:text-ink")}>
      {mark}
    </Link>
  );
}

/**
 * A month of reading as a calendar, and the day picked from it. Each day is a number over a
 * square shaded by how much was read (the shades of the year of squares on Stats, at a size a
 * finger can hit). The days' panels are drawn by the server; this shows the picked one.
 */
export function HistoryCalendar({
  month,
  title,
  weeks,
  today,
  startDay,
  previous,
  next,
  readingDays,
  summary,
  panels,
}: {
  month: string;
  title: string;
  weeks: (CalendarDay | null)[][];
  today: string;
  startDay: string;
  previous: { href: string; label: string } | null;
  next: { href: string; label: string } | null;
  /** "18 reading days", and under it what they added up to. */
  readingDays: string;
  summary: string;
  panels: Record<string, ReactNode>;
}) {
  const [picked, setPicked] = useState(startDay);
  const grid = useRef<HTMLDivElement>(null);

  function pick(date: string) {
    setPicked(date);
    // The address keeps the day, so coming back from a book lands on it again.
    window.history.replaceState(null, "", `?month=${month}&day=${date}`);
  }

  // Arrow keys walk the days, as in any calendar; Tab reaches the picked day alone.
  function onKeyDown(e: KeyboardEvent<HTMLDivElement>) {
    const step = { ArrowLeft: -1, ArrowRight: 1, ArrowUp: -7, ArrowDown: 7 }[e.key];
    const from = (e.target as HTMLElement).dataset.date;
    if (!step || !from) return;
    const to = grid.current?.querySelector<HTMLButtonElement>(`button[data-date="${addDays(from, step)}"]:not(:disabled)`);
    if (!to) return;
    e.preventDefault();
    to.focus();
  }

  return (
    <div className="grid grid-cols-1 items-start gap-6 lg:grid-cols-[24rem_minmax(0,1fr)]">
      <Card className="flex flex-col gap-4 p-card lg:sticky lg:top-24">
        <div className="flex items-center justify-between gap-2">
          <h2 className="font-display text-xl font-semibold tracking-tight text-ink">{title}</h2>
          {/* The arrows sit 44px apart, center to center, so each has its own room under a finger. */}
          <div className="flex items-center gap-3">
            {(picked !== today || month !== today.slice(0, 7)) &&
              (month === today.slice(0, 7) ? (
                <button type="button" onClick={() => pick(today)} className={buttonClasses({ variant: "ghost", size: "sm" })}>
                  Today
                </button>
              ) : (
                <Link href="/stats/history" scroll={false} className={buttonClasses({ variant: "ghost", size: "sm" })}>
                  Today
                </Link>
              ))}
            <Arrow href={previous?.href ?? null} label={previous?.label ?? ""} back />
            <Arrow href={next?.href ?? null} label={next?.label ?? ""} />
          </div>
        </div>

        <div ref={grid} role="group" aria-label={title} onKeyDown={onKeyDown} className="flex flex-col gap-1">
          <div aria-hidden className="grid grid-cols-7 text-center text-xs text-ink-faint">
            {WEEKDAYS.map(([letter, name]) => (
              <span key={name}>{letter}</span>
            ))}
          </div>
          {weeks.map((week, w) => (
            <div key={w} className="grid grid-cols-7">
              {week.map((day, d) =>
                day ? (
                  <button
                    key={day.date}
                    type="button"
                    data-date={day.date}
                    disabled={day.future}
                    tabIndex={day.date === picked ? 0 : -1}
                    aria-label={day.label}
                    aria-pressed={day.date === picked}
                    aria-current={day.date === today ? "date" : undefined}
                    onClick={() => pick(day.date)}
                    className={cn("flex min-h-11 flex-col items-center gap-0.5 rounded-xl py-1 transition-colors duration-150", !day.future && "hover:bg-surface-sunken/60")}
                  >
                    <span
                      className={cn(
                        "text-xs tabular-nums",
                        day.future ? "text-ink-faint/60" : day.date === today ? "font-semibold text-accent" : day.date === picked ? "font-semibold text-ink" : "text-ink-muted",
                      )}
                    >
                      {Number(day.date.slice(8))}
                    </span>
                    {/* The picked day wears a ring around its square, whatever its shade. */}
                    <span className={cn("rounded-[11px] p-[3px] ring-2 ring-inset", day.date === picked ? "ring-ink" : "ring-transparent")}>
                      {/* A day to come is an outline, so the month keeps its shape; a day marked as read is a dashed one. */}
                      <span
                        className={cn(
                          "block size-7 rounded-[8px]",
                          day.future ? "border border-line" : day.fixed ? "border border-dashed border-accent/70" : LEVEL_CLASS[day.level],
                        )}
                      />
                    </span>
                  </button>
                ) : (
                  <span key={`${w}-${d}`} />
                ),
              )}
            </div>
          ))}
        </div>

        <div className="flex flex-col gap-3 border-t border-line pt-4">
          <p className="flex flex-col gap-0.5 text-sm">
            <span className="font-semibold text-ink">{readingDays}</span>
            {summary && <span className="text-ink-muted">{summary}</span>}
          </p>
          <span aria-hidden className="flex items-center justify-end gap-1.5 text-xs text-ink-faint">
            <span>Less</span>
            {LEVEL_CLASS.map((c) => (
              <span key={c} className={cn("size-3 rounded-[3px]", c)} />
            ))}
            <span>More</span>
          </span>
        </div>
      </Card>

      <div aria-live="polite" className="min-w-0">
        {panels[picked]}
      </div>
    </div>
  );
}
