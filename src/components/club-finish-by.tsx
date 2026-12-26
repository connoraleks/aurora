"use client";

import { useId, useState, useTransition } from "react";
import { setClubFinishByAction } from "@/app/(app)/clubs/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { CLUB_FINISH_DAYS, finishByStatus } from "@/domain/club-hub";
import { latestFinishBy } from "@/domain/finish-by";
import { addDays } from "@/domain/stats";

/**
 * The day a club aims to finish its book by, under the book on the club page and its Books page.
 * The owner and admins set, change or remove it right there; members see it once there is one.
 * It needs no meeting. The iPhone app has the same row (ios/Aurora/Clubs/ClubFinishBy.swift).
 */
export function ClubFinishBy({
  clubId,
  clubBookId,
  title,
  finishBy,
  today,
  canEdit,
}: {
  clubId: string;
  clubBookId: string;
  title: string;
  /** YYYY-MM-DD */
  finishBy: string | null;
  today: string;
  canEdit: boolean;
}) {
  const id = useId();
  const [editing, setEditing] = useState(false);
  const [day, setDay] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [pending, start] = useTransition();
  if (!finishBy && !canEdit) return null;

  const open = () => {
    // A date that has passed starts over, where the picker can show it.
    setDay(finishBy && finishBy >= today ? finishBy : addDays(today, CLUB_FINISH_DAYS));
    setError(null);
    setEditing(true);
  };
  const save = (next: string | null) =>
    start(async () => {
      const answer = await setClubFinishByAction({ clubId, clubBookId, finishBy: next }).catch(() => ({
        error: "Couldn't reach Book Worms. Check your connection and try again.",
      }));
      if (answer.error) setError(answer.error);
      else setEditing(false);
    });

  if (!editing) {
    return (
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-col">
          <span className="text-xs font-semibold text-ink-muted">Finish by</span>
          <span className={finishBy ? "font-medium text-ink" : "text-sm text-ink-muted"}>{finishByStatus(finishBy, today)}</span>
        </div>
        {canEdit && (
          <Button
            size="sm"
            variant="secondary"
            onClick={open}
            aria-label={finishBy ? `Change the finish date for ${title}` : `Set a date to finish ${title} by`}
          >
            {finishBy ? "Change" : "Set a date"}
          </Button>
        )}
      </div>
    );
  }
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        save(day);
      }}
      className="flex animate-settle-in flex-col gap-3"
    >
      <div className="flex flex-col gap-1.5">
        <label htmlFor={id} className="text-xs font-semibold text-ink-muted">
          Finish by
        </label>
        <Input
          id={id}
          type="date"
          required
          autoFocus
          min={today}
          max={latestFinishBy(today)}
          value={day}
          onChange={(e) => setDay(e.target.value)}
          style={{ width: "11rem" }}
        />
        <p className="text-sm text-ink-muted">The whole club sees this day. Members with the book also see it in their goals.</p>
      </div>
      {error && (
        <p role="alert" className="text-sm text-danger">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <Button type="submit" size="sm" disabled={pending}>
          {pending ? "Saving…" : "Save"}
        </Button>
        <Button type="button" size="sm" variant="ghost" disabled={pending} onClick={() => setEditing(false)}>
          Cancel
        </Button>
        {finishBy && (
          <Button type="button" size="sm" variant="ghost" disabled={pending} onClick={() => save(null)}>
            Remove the date
          </Button>
        )}
      </div>
    </form>
  );
}
