import { pickVoteCard } from "@/domain/pick-vote";
import { getPickVote } from "@/lib/pick-vote";
import { renderShareCard } from "@/lib/share-card";

/**
 * GET /pick/<code>/picture → image/png: the books up for a vote, for the preview a chat shows
 * beside its link. The same drawing as the picture its reader shares, with their name on it, as
 * on the page itself. Held for ten minutes at most, so a vote taken down is soon gone here too.
 */
export async function GET(_request: Request, { params }: RouteContext<"/pick/[code]/picture">) {
  const vote = await getPickVote((await params).code);
  const data = vote && pickVoteCard(vote, vote.name);
  if (!data) return new Response("Not found", { status: 404, headers: { "Cache-Control": "no-store" } });
  try {
    const image = await renderShareCard({ kind: "pick_vote", data }, "square", "night");
    const png = await image.arrayBuffer();
    return new Response(png, { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=0, s-maxage=600" } });
  } catch {
    return new Response("The picture couldn't be drawn.", { status: 500, headers: { "Cache-Control": "no-store" } });
  }
}
