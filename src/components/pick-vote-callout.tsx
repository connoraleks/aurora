import { ButtonLink } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { PICK_VOTE_INVITE, PICK_VOTE_PATH, PICK_VOTE_TITLE, pickVoteTimeLeft, votesLabel } from "@/domain/pick-vote";
import { loadMyPickVote } from "@/lib/pick-vote";
import { createClient } from "@/lib/supabase/server";

/** On Discover: ask friends which book to read next, or how the vote you have open is going. */
export async function PickVoteCallout() {
  const { ready, vote } = await loadMyPickVote(await createClient());
  if (!ready) return null;
  const open = vote && !vote.closed ? vote : null;
  return (
    <Card className="mb-10 flex flex-wrap items-center justify-between gap-x-6 gap-y-4 p-card">
      <div className="flex max-w-prose min-w-0 flex-col gap-1">
        <h2 className="font-display text-xl font-semibold tracking-tight text-ink">{open ? "Your vote is open" : PICK_VOTE_TITLE}</h2>
        <p className="text-sm text-ink-muted">{open ? `${votesLabel(open.total)} so far. ${pickVoteTimeLeft(open.closesAt)}.` : PICK_VOTE_INVITE}</p>
      </div>
      <ButtonLink href={PICK_VOTE_PATH} variant="secondary">
        {open ? "See the vote" : "Ask friends"}
      </ButtonLink>
    </Card>
  );
}
