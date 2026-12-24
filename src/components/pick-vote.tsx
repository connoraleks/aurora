import { ProgressBar } from "@/components/ui/progress";
import { votesLabel } from "@/domain/pick-vote";

/** "4 votes" over its share of them all. */
export function VoteCount({ votes, total, title }: { votes: number; total: number; title: string }) {
  return (
    <div className="flex flex-col gap-1.5 pt-1">
      <p className="text-sm font-medium text-ink tabular-nums">{votesLabel(votes)}</p>
      <ProgressBar value={total > 0 ? (votes / total) * 100 : 0} label={`${title}: ${votesLabel(votes)} of ${total}`} />
    </div>
  );
}
