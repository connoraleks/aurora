import { parseClubLook } from "@/domain/club-look";
import { clubShowingCard } from "@/domain/club-showing";
import { normalizeInviteCode } from "@/domain/invites";
import { inviteShowing, previewInvite } from "@/lib/club-invite-preview";
import { linkPicture } from "@/lib/link-picture";

/**
 * GET /join/<code>/picture → image/png: the books a club is voting on or has up next, for the
 * preview a chat shows beside a shared link. The same drawing as the picture its members share.
 * Only for a link made to be shared. Held for ten minutes at most, so it follows the club and a
 * link that's stopped is soon gone here too.
 */
export async function GET(_request: Request, { params }: RouteContext<"/join/[code]/picture">) {
  const invite = await previewInvite(normalizeInviteCode((await params).code));
  const data = invite && clubShowingCard(invite.club_name, parseClubLook(invite), inviteShowing(invite));
  return linkPicture(data ? { kind: "club_showing", data } : null);
}
