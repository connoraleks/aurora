"use client";

import { useState, useTransition } from "react";
import { setBuddyScheduleAction } from "@/app/(app)/books/friend-note-actions";
import { Alert } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { LABEL_MAX, MAX_WEEKS, currentWeekIndex, datesLine, shortDate, splitIntoWeeks, weekCount, weekStatus, type BuddyWeek, type ScheduleChapter } from "@/domain/buddy-schedule";
import { isBuddyHost, type BuddyRead } from "@/domain/friend-notes";

const STATUS: Record<ReturnType<typeof weekStatus>, string | null> = { done: "Done", now: "This week", behind: "Catch up", later: null };

/** The weeks, each with its dates, what it covers and where the viewer stands. */
function WeekList({ weeks, myPercent, today }: { weeks: BuddyWeek[]; myPercent: number | null; today: string }) {
  const current = currentWeekIndex(weeks, today);
  return (
    <ol className="flex flex-col divide-y divide-line">
      {weeks.map((w, i) => {
        const status = STATUS[weekStatus(w, myPercent, today)];
        return (
          <li key={`${i}-${w.starts_on}`} className={`flex items-center gap-3 py-2.5 ${i === current ? "font-medium" : ""}`} aria-current={i === current ? "step" : undefined}>
            <div className="flex min-w-0 flex-1 flex-col">
              <span className="text-xs text-ink-faint">
                Week {i + 1} · {shortDate(w.starts_on)} – {shortDate(w.ends_on)}
              </span>
              <span className="truncate text-sm text-ink">{w.label}</span>
            </div>
            {status && <span className={`shrink-0 text-xs ${status === "Done" ? "text-ink-muted" : "text-accent"}`}>{status}</span>}
          </li>
        );
      })}
    </ol>
  );
}

/**
 * A buddy read's dates and weekly schedule. Everyone sees the weeks; hosts and co-hosts can
 * pick the dates and "Split it into weeks" (by chapter, page or percent), rename a week, and
 * save. Readers get a reminder the morning each week starts.
 */
export function BuddySchedule({ read, viewerId, chapters, pageCount, today }: { read: BuddyRead; viewerId: string; chapters: ScheduleChapter[]; pageCount: number | null; today: string }) {
  const host = isBuddyHost(read);
  const myPercent = read.members.find((m) => m.id === viewerId)?.percent ?? null;
  const [editing, setEditing] = useState(false);
  const [startsOn, setStartsOn] = useState(read.starts_on ?? "");
  const [endsOn, setEndsOn] = useState(read.ends_on ?? "");
  const [weeks, setWeeks] = useState<BuddyWeek[]>(read.weeks);
  const [error, setError] = useState<string | null>(null);
  const [pending, start] = useTransition();

  const datesOk = !!startsOn && !!endsOn && endsOn >= startsOn;
  const count = datesOk ? weekCount(startsOn, endsOn) : 0;
  const fits = weeks.length === 0 || (weeks[0].starts_on === startsOn && weeks[weeks.length - 1].ends_on === endsOn);

  const open = () => {
    setStartsOn(read.starts_on ?? today);
    setEndsOn(read.ends_on ?? "");
    setWeeks(read.weeks);
    setError(null);
    setEditing(true);
  };
  const save = (clear = false) =>
    start(async () => {
      const r = await setBuddyScheduleAction(
        clear ? { id: read.id, startsOn: null, endsOn: null, weeks: [] } : { id: read.id, startsOn: startsOn || null, endsOn: endsOn || null, weeks: fits ? weeks : [] },
      );
      if (r.error) setError(r.error);
      else setEditing(false);
    });

  const dates = datesLine(read.starts_on, read.ends_on);

  if (editing) {
    return (
      <div className="flex flex-col gap-4">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <label className="flex flex-col gap-1.5 text-sm text-ink-muted">
            Start
            <Input type="date" value={startsOn} onChange={(e) => setStartsOn(e.target.value)} />
          </label>
          <label className="flex flex-col gap-1.5 text-sm text-ink-muted">
            Finish by
            <Input type="date" value={endsOn} min={startsOn || undefined} onChange={(e) => setEndsOn(e.target.value)} />
          </label>
        </div>
        {startsOn && endsOn && !datesOk && <p className="text-sm text-danger">Pick a finish date after the start.</p>}
        {datesOk && (
          <div className="flex flex-col gap-2">
            <div>
              <Button type="button" size="sm" variant="secondary" onClick={() => setWeeks(splitIntoWeeks({ startsOn, endsOn, chapters, pageCount }))}>
                {weeks.length > 0 ? "Split it again" : "Split it into weeks"}
              </Button>
            </div>
            <p className="text-xs text-ink-faint">
              {count === MAX_WEEKS ? `${MAX_WEEKS} weeks at most. ` : `${count} ${count === 1 ? "week" : "weeks"}, `}
              {chapters.length >= count ? "split by chapter." : pageCount ? "split by page." : "split by percent (this book has no chapter list yet)."} Everyone gets a reminder the morning each
              week starts.
            </p>
          </div>
        )}
        {weeks.length > 0 && !fits && <p className="text-sm text-ink-muted">The dates changed. Split it again to fit them, or save the dates without weeks.</p>}
        {weeks.length > 0 && fits && (
          <ol className="flex flex-col gap-2">
            {weeks.map((w, i) => (
              <li key={`${i}-${w.starts_on}`} className="flex flex-col gap-1">
                <span className="text-xs text-ink-faint">
                  Week {i + 1} · {shortDate(w.starts_on)} – {shortDate(w.ends_on)}
                </span>
                <Input
                  value={w.label}
                  maxLength={LABEL_MAX}
                  aria-label={`What week ${i + 1} covers`}
                  onChange={(e) => setWeeks(weeks.map((x, j) => (j === i ? { ...x, label: e.target.value } : x)))}
                />
              </li>
            ))}
          </ol>
        )}
        {error && <Alert tone="danger">{error}</Alert>}
        <div className="flex flex-wrap gap-2">
          <Button type="button" size="sm" disabled={pending || (!!startsOn && !!endsOn && !datesOk) || weeks.some((w) => !w.label.trim())} onClick={() => save()}>
            {pending ? "Saving…" : "Save"}
          </Button>
          <Button type="button" size="sm" variant="ghost" disabled={pending} onClick={() => setEditing(false)}>
            Cancel
          </Button>
          {(read.starts_on || read.ends_on || read.weeks.length > 0) && (
            <Button type="button" size="sm" variant="ghost" disabled={pending} onClick={() => save(true)}>
              Clear the schedule
            </Button>
          )}
        </div>
      </div>
    );
  }

  return (
    <div className="flex flex-col gap-3">
      {dates && <p className="text-sm text-ink-muted">{dates}</p>}
      {read.weeks.length > 0 ? (
        <WeekList weeks={read.weeks} myPercent={myPercent} today={today} />
      ) : (
        <p className="text-sm text-ink-muted">
          {host
            ? "Pick dates and split the book into weeks. Everyone gets a reminder the morning each week starts."
            : dates
              ? "No weekly schedule yet. The hosts can add one."
              : "No dates yet. The hosts can add them."}
        </p>
      )}
      {host && (
        <div>
          <Button type="button" size="sm" variant="secondary" onClick={open}>
            {read.weeks.length > 0 || dates ? "Change the schedule" : "Add a schedule"}
          </Button>
        </div>
      )}
    </div>
  );
}
