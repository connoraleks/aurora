"use client";

import { useActionState, useState } from "react";
import { setClubGoalAction, type ClubGoalState } from "@/app/(app)/clubs/[clubId]/goal/actions";
import { GoalRing } from "@/components/reading-goal";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/field";
import { ProgressBar } from "@/components/ui/progress";
import {
  CLUB_GOAL_LIMITS,
  clubGoalAhead,
  clubGoalFraction,
  clubGoalMine,
  clubGoalPace,
  clubGoalProgress,
  clubGoalTitle,
  suggestedClubTarget,
  type ClubGoalKind,
  type ClubGoalRow,
  type ClubWithGoal,
} from "@/domain/club-goals";
import { cn } from "@/lib/cn";
import { percentText } from "@/domain/progress";
import { formatCount } from "@/domain/words";

/** Set or change a club's goal: books or pages, and how many. */
export function ClubGoalForm({
  clubId,
  year,
  members,
  current,
  onDone,
}: {
  clubId: string;
  year: number;
  members: number;
  current: { kind: ClubGoalKind; target: number } | null;
  onDone?: () => void;
}) {
  const [kind, setKind] = useState<ClubGoalKind>(current?.kind ?? "books");
  const [target, setTarget] = useState(String(current?.target ?? suggestedClubTarget("books", members)));
  const [state, action] = useActionState<ClubGoalState, FormData>(async (prev, form) => {
    const next = await setClubGoalAction(prev, form);
    if (next.ok) onDone?.();
    return next;
  }, {});
  const pick = (next: ClubGoalKind) => {
    if (next === kind) return;
    setKind(next);
    setTarget(String(current?.kind === next ? current.target : suggestedClubTarget(next, members)));
  };
  return (
    <form action={action} className="flex flex-col gap-3">
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="year" value={year} />
      <input type="hidden" name="kind" value={kind} />
      <fieldset className="flex flex-col gap-2">
        <legend className="mb-1 text-sm font-medium text-ink">Count</legend>
        <div className="flex gap-2">
          {(["books", "pages"] as const).map((k) => (
            <button
              key={k}
              type="button"
              aria-pressed={kind === k}
              onClick={() => pick(k)}
              className={cn(
                "h-9 rounded-full border px-4 text-sm font-semibold transition-colors",
                kind === k ? "border-transparent bg-primary text-primary-ink" : "border-line text-ink-muted hover:text-ink",
              )}
            >
              {k === "books" ? "Books finished" : "Pages read"}
            </button>
          ))}
        </div>
      </fieldset>
      <div className="flex flex-wrap items-center gap-2">
        <label className="flex items-center gap-2 text-sm whitespace-nowrap text-ink-muted">
          <Input
            name="target"
            type="number"
            inputMode="numeric"
            min={CLUB_GOAL_LIMITS[kind].min}
            max={CLUB_GOAL_LIMITS[kind].max}
            step={kind === "pages" ? 100 : 1}
            value={target}
            onChange={(e) => setTarget(e.target.value)}
            style={{ width: kind === "pages" ? "8rem" : "5.5rem" }}
            aria-label={`${kind === "books" ? "Books" : "Pages"} to read together in ${year}`}
          />
          {kind} together in {year}
        </label>
        <Button type="submit" size="sm">
          {current ? "Save" : "Set the goal"}
        </Button>
      </div>
      <p className="text-xs text-ink-faint">
        {kind === "books"
          ? `About a book a month each is ${formatCount(suggestedClubTarget("books", members))} for ${members} ${members === 1 ? "member" : "members"}.`
          : `About 300 pages a month each is ${formatCount(suggestedClubTarget("pages", members))} for ${members} ${members === 1 ? "member" : "members"}.`}
      </p>
      {state.error && (
        <p role="alert" className="text-sm text-danger">
          {state.error}
        </p>
      )}
    </form>
  );
}

/** Take a goal down (an empty target). */
export function RemoveClubGoal({ clubId, year, kind }: { clubId: string; year: number; kind: ClubGoalKind }) {
  const [state, action] = useActionState<ClubGoalState, FormData>(setClubGoalAction, {});
  return (
    <form action={action} className="flex flex-col gap-1">
      <input type="hidden" name="clubId" value={clubId} />
      <input type="hidden" name="year" value={year} />
      <input type="hidden" name="kind" value={kind} />
      <input type="hidden" name="target" value="" />
      <Button type="submit" size="sm" variant="ghost" className="self-start">
        Remove the goal
      </Button>
      {state.error && <p className="text-sm text-danger">{state.error}</p>}
    </form>
  );
}

/** The goal as a ring and a few lines: how far, how it's going, what you added. */
export function ClubGoalProgress({
  goal,
  today,
  large = false,
}: {
  goal: { kind: ClubGoalKind; target: number; progress: number; year: number; my_amount: number | null };
  today: string;
  large?: boolean;
}) {
  const pace = clubGoalPace(goal, today);
  const percent = clubGoalFraction(goal) * 100;
  return (
    <div className="flex items-center gap-5">
      <GoalRing percent={percent} size={large ? 112 : 80}>
        <span className={cn("font-display leading-none font-semibold text-ink tabular-nums", large ? "text-2xl" : "text-lg")}>
          {percentText(percent)}
        </span>
      </GoalRing>
      <div className="flex min-w-0 flex-col gap-1">
        <p className={cn("font-medium text-ink", large && "font-display text-xl")}>{clubGoalTitle(goal)}</p>
        <p className="text-sm text-ink-muted tabular-nums">{clubGoalProgress(goal)}</p>
        <p
          className={cn(
            "text-sm",
            pace.status === "behind" || pace.status === "over"
              ? "text-warning"
              : pace.status === "done" || pace.status === "ahead"
                ? "text-success"
                : "text-ink-muted",
          )}
        >
          {pace.line}
        </p>
        {goal.my_amount !== null && goal.my_amount > 0 && (
          <p className="text-xs text-ink-faint tabular-nums">{clubGoalMine(goal.kind, goal.my_amount)}</p>
        )}
      </div>
    </div>
  );
}

/** One club in a list of clubs: its name, and its goal with a bar, or that it has none yet. */
export function ClubGoalSummary({ club: { name, goal } }: { club: ClubWithGoal }) {
  const set =
    goal?.kind && goal.target ? { kind: goal.kind, target: goal.target, year: goal.year, progress: goal.progress } : null;
  return (
    <span className="flex flex-col gap-2">
      <span className="font-display text-lg font-semibold text-ink">{name}</span>
      {set ? (
        <>
          <span className="text-sm text-ink-muted">{clubGoalTitle(set)}</span>
          <ProgressBar value={clubGoalFraction(set) * 100} label={`${name}: ${clubGoalProgress(set)}`} />
          <span className="text-xs text-ink-faint tabular-nums">{clubGoalProgress(set)}</span>
        </>
      ) : (
        <span className="text-sm text-ink-muted">{goal?.can_edit ? "No goal yet. Set one." : "No goal yet"}</span>
      )}
    </span>
  );
}

/**
 * In December, under this year's goal: next year's, or a way to set it for the owner and
 * admins. The same line your own goal has.
 */
export function ClubGoalAhead({ clubId, goal, members }: { clubId: string; goal: ClubGoalRow; members: number }) {
  const [editing, setEditing] = useState(false);
  const set = goal.kind && goal.target ? { kind: goal.kind, target: goal.target } : null;
  return (
    <div className="flex flex-col gap-3 border-t border-line pt-4">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <p className="text-sm text-ink-muted">{clubGoalAhead(goal)}</p>
        {goal.can_edit && !editing && (
          <Button size="sm" variant="secondary" aria-label={set ? `Change the ${goal.year} goal` : undefined} onClick={() => setEditing(true)}>
            {set ? "Change" : `Set a ${goal.year} goal`}
          </Button>
        )}
      </div>
      {editing && <ClubGoalEditing clubId={clubId} year={goal.year} members={members} current={set} onDone={() => setEditing(false)} />}
    </div>
  );
}

/** A goal screen's editor: the form for a new goal, or a "Change goal" link that opens it. */
export function ClubGoalEditor({
  clubId,
  year,
  members,
  current,
}: {
  clubId: string;
  year: number;
  members: number;
  current: { kind: ClubGoalKind; target: number } | null;
}) {
  const [editing, setEditing] = useState(false);
  if (!current) return <ClubGoalForm clubId={clubId} year={year} members={members} current={null} />;
  if (!editing) {
    return (
      <button type="button" onClick={() => setEditing(true)} className="tap-target self-start text-sm text-ink-muted hover:text-ink">
        Change the goal
      </button>
    );
  }
  return <ClubGoalEditing clubId={clubId} year={year} members={members} current={current} onDone={() => setEditing(false)} />;
}

/** The form opened from a button: with a way out, and one to take a goal down. */
function ClubGoalEditing({
  clubId,
  year,
  members,
  current,
  onDone,
}: {
  clubId: string;
  year: number;
  members: number;
  current: { kind: ClubGoalKind; target: number } | null;
  onDone: () => void;
}) {
  return (
    <div className="flex animate-settle-in flex-col gap-3">
      <ClubGoalForm clubId={clubId} year={year} members={members} current={current} onDone={onDone} />
      <div className="flex flex-wrap gap-2">
        <Button size="sm" variant="ghost" edge="start" onClick={onDone}>
          Cancel
        </Button>
        {current && <RemoveClubGoal clubId={clubId} year={year} kind={current.kind} />}
      </div>
    </div>
  );
}
