"use client";

import { useState, type ReactNode } from "react";
import { VOTE_STEPS, voteStep, type VoteStatus } from "@/domain/book-vote";
import { cn } from "@/lib/cn";

/**
 * Where the vote is: Nominate, Vote, Winner. It opens on the step the round is at, and the ones
 * before it can be tapped to look back: what was nominated, how you voted. `views` has what each
 * step shows, in order, up to the one it's at.
 */
export function VoteSteps({ status, views }: { status: VoteStatus; views: ReactNode[] }) {
  const at = voteStep(status);
  const [shown, setShown] = useState(at);
  // What shows with the page is just there; what's tapped after that arrives.
  const [moved, setMoved] = useState(false);
  return (
    <>
      <div className="px-card pt-card">
        <ol className="flex gap-1.5" aria-label="Steps of the vote">
          {VOTE_STEPS.map((name, i) => {
            const label = (
              <>
                <span className={cn("h-1 w-full rounded-full transition-colors", i === shown ? "bg-accent" : i <= at ? "bg-accent/50" : "bg-surface-sunken")} />
                <span>
                  {i + 1} {name}
                </span>
              </>
            );
            const look = "flex w-full flex-col items-start gap-1.5 text-xs";
            return (
              <li key={name} className="flex-1">
                {i > at || at === 0 ? (
                  <span aria-current={i === at ? "step" : undefined} className={cn(look, i === shown ? "font-semibold text-accent" : "text-ink-faint")}>
                    {label}
                  </span>
                ) : (
                  <button
                    type="button"
                    aria-current={i === shown ? "step" : undefined}
                    onClick={() => {
                      setShown(i);
                      setMoved(true);
                    }}
                    className={cn(look, "tap-target transition-colors", i === shown ? "font-semibold text-accent" : "text-ink-muted hover:text-ink")}
                  >
                    {label}
                  </button>
                )}
              </li>
            );
          })}
        </ol>
      </div>
      {/* All of them stay, so a ballot being changed is as you left it when you come back to it. */}
      {views.map((view, i) => (
        <div key={VOTE_STEPS[i]} hidden={i !== shown} className={cn(moved && "animate-settle-in")}>
          {view}
        </div>
      ))}
    </>
  );
}
