"use client";

import { useId, useState, useTransition } from "react";
import { setClubFinishByAction } from "@/app/(app)/clubs/actions";
import { Button } from "@/components/ui/button";
import { ErrorText } from "@/components/ui/error-text";
import { Input } from "@/components/ui/field";
import { CLUB_FINISH_DAYS, finishByShort, finishByStatus } from "@/domain/club-hub";
import { latestFinishBy } from "@/domain/finish-by";
import { addDays } from "@/domain/stats";
import { cn } from "@/lib/cn";

/**
 * The day a club aims to finish its book by, under the book on the club page and its Books page.
 * The owner and admins set, change or remove it right there; members see it once there is one.
 * It needs no meeting. `beside`: one short line for beside the book's name in the club's room,
 * which is itself the button for whoever can change it. The iPhone app has the same row (ios/Aurora/Clubs/ClubFinishBy.swift).
 */
export function ClubFinishBy({
  clubId,
  clubBookId,
  title,
  finishBy,
  today,
  canEdit,
  beside = false,
}: {
  clubId: string;
  clubBookId: string;
  title: string;
  /** YYYY-MM-DD */
  finishBy: string | null;
  today: string;
  canEdit: boolean;
  beside?: boolean;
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

  if (!editing && beside) {
    const words = finishByShort(finishBy, today) ?? "Set a date";
    if (!canEdit) return <span className="text-sm text-ink-muted">{words}</span>;
    return (
      <button
        type="button"
        onClick={open}
        aria-label={finishBy ? `Finish ${title} ${words}. Change the date` : `Set a date to finish ${title} by`}
        className="tap-target text-left text-sm text-ink-muted underline decoration-line-strong underline-offset-4 hover:text-ink"
      >
        {words}
      </button>
    );
  }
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
      className={cn("flex animate-settle-in flex-col gap-3", beside && "w-full")}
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
      {error && <ErrorText>{error}</ErrorText>}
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
