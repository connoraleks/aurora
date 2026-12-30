import { pickVoteCard } from "@/domain/pick-vote";
import { linkPicture } from "@/lib/link-picture";
import { getPickVote } from "@/lib/pick-vote";

/**
 * GET /pick/<code>/picture → image/png: the books up for a vote, for the preview a chat shows
 * beside its link. The same drawing as the picture its reader shares, with their name on it, as
 * on the page itself. Held for ten minutes at most, so a vote taken down is soon gone here too.
 */
export async function GET(_request: Request, { params }: RouteContext<"/pick/[code]/picture">) {
  const vote = await getPickVote((await params).code);
  const data = vote && pickVoteCard(vote, vote.name);
  return linkPicture(data ? { kind: "pick_vote", data } : null);
}
