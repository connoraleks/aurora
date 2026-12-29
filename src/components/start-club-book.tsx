"use client";

import { useId, useState, type ReactNode } from "react";
import { startClubBookAction } from "@/app/(app)/clubs/actions";
import { AskFirst } from "@/components/ui/ask-first";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { NOT_YET, START_TELLS, startBookQuestion, waitsUntilStarted } from "@/domain/club-books";
import { CLUB_FINISH_DAYS } from "@/domain/club-hub";
import { addDays } from "@/domain/days";
import { latestFinishBy, planDate } from "@/domain/finish-by";

/**
 * "Start Stoner", for a club's admins: on the Winner step, the club page and in Up next. Asks
 * first, because the book being read ends for everyone, with the day to finish the new one by in
 * the same question. The iPhone's is ios/Aurora/Clubs/StartClubBook.swift.
 */
export function StartClubBook({
  clubId,
  clubBookId,
  title,
  finishBy,
  current,
  today,
  look,
  children,
}: {
  clubId: string;
  clubBookId: string;
  title: string;
  /** The day it already has, YYYY-MM-DD. */
  finishBy: string | null;
  /** The book being read, which ends; null for none. */
  current: string | null;
  today: string;
  /** `big`: a panel with a full button, for the Winner step. `row`: "Start", at the end of the book's row. `quiet`: the same without a shape. */
  look: "big" | "row" | "quiet";
  /** In the big one's panel, over the button. */
  children?: ReactNode;
}) {
  const [asking, setAsking] = useState(false);
  const [day, setDay] = useState(finishBy && finishBy >= today ? finishBy : addDays(today, CLUB_FINISH_DAYS));
  const label = `Start ${title}`;
  if (!asking) {
    return look === "big" ? (
      <div className="flex flex-col gap-4 rounded-xl border border-line bg-surface-sunken p-4">
        {children}
        <Button size="lg" className="w-full" onClick={() => setAsking(true)}>
          {label}
        </Button>
        <p className="text-center text-sm text-ink-muted">{waitsUntilStarted(title)}</p>
      </div>
    ) : (
      <Button size="sm" variant={look === "row" ? "secondary" : "ghost"} aria-label={label} onClick={() => setAsking(true)}>
        Start
      </Button>
    );
  }
  return (
    <AskFirst
      {...startBookQuestion(title, current)}
      confirmLabel={label}
      cancelLabel={NOT_YET}
      action={startClubBookAction}
      fields={{ clubId, clubBookId, finishBy: day }}
      onCancel={() => setAsking(false)}
      big={look === "big"}
    >
      <FinishDay title={title} day={day} today={today} onChange={setDay} />
      <p className="text-sm text-ink-muted">{START_TELLS}</p>
    </AskFirst>
  );
}

/** "Finish Stoner by January 31": tapped, the day can be changed or left out. */
function FinishDay({ title, day, today, onChange }: { title: string; day: string; today: string; onChange: (day: string) => void }) {
  const id = useId();
  const [editing, setEditing] = useState(false);
  return (
    <div className="flex min-h-12 flex-wrap items-center justify-between gap-x-4 gap-y-2 border-y border-line py-2 text-sm">
      <label htmlFor={editing ? id : undefined}>Finish {title} by</label>
      {editing ? (
        <span className="flex items-center gap-2">
          <Input id={id} type="date" autoFocus min={today} max={latestFinishBy(today)} value={day} onChange={(e) => onChange(e.target.value)} style={{ width: "10rem" }} />
          <Button
            size="sm"
            variant="ghost"
            edge="end"
            onClick={() => {
              onChange("");
              setEditing(false);
            }}
          >
            No date
          </Button>
        </span>
      ) : (
        <button
          type="button"
          onClick={() => {
            if (!day) onChange(addDays(today, CLUB_FINISH_DAYS));
            setEditing(true);
          }}
          aria-label={day ? `${planDate(day, today)}. Change the day to finish ${title} by` : `No date. Set a day to finish ${title} by`}
          className="tap-target font-semibold text-ink underline decoration-line-strong underline-offset-4"
        >
          {day ? planDate(day, today) : "No date"}
        </button>
      )}
    </div>
  );
}
