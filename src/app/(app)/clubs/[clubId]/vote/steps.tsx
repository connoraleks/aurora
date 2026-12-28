import { VOTE_STEPS, voteStep, type VoteStatus } from "@/domain/book-vote";
import { cn } from "@/lib/cn";

/** Where the vote is: Nominate, Vote, Winner, with the step it's on lit. */
export function VoteSteps({ status }: { status: VoteStatus }) {
  const on = voteStep(status);
  return (
    <ol className="flex gap-1.5" aria-label="Steps of the vote">
      {VOTE_STEPS.map((name, i) => (
        <li
          key={name}
          aria-current={i === on ? "step" : undefined}
          className={cn("flex flex-1 flex-col gap-1.5 text-xs", i === on ? "font-semibold text-accent" : "text-ink-faint")}
        >
          <span className={cn("h-1 rounded-full", i === on ? "bg-accent" : i < on ? "bg-accent/50" : "bg-surface-sunken")} />
          <span>
            {i + 1} {name}
            {i < on && <span className="sr-only"> (done)</span>}
          </span>
        </li>
      ))}
    </ol>
  );
}
