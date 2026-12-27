import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { PersonLink } from "@/components/person-link";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { canChangeRole, canEditClub, canLeave, canRemove, isOwner } from "@/domain/club-roles";
import { ROOM_WORDS, roomKeepsakeChoices } from "@/domain/club-room";
import { MEMBERS_SHARE } from "@/domain/club-showing";
import { countOpenReports, getClub } from "@/lib/data";
import { getClubChatOn } from "@/lib/chat";
import { getRoomLook } from "@/lib/club-room";
import { getMembersShare } from "@/lib/club-showing";
import { getClubSuperlatives } from "@/lib/club-superlatives";
import { getMyEarnedKeepsakes } from "@/lib/profile-space";
import { getViewer } from "@/lib/supabase/server";
import { removeMemberAction, setMemberRoleAction } from "./actions";
import { ReportClub } from "./report-club";
import { ClubChatSwitch, ClubDetailsForm, ClubLookForm, ClubRoomForm, ClubSuperlativesSwitch, DeleteClub, LeaveClub, MembersShareSwitch, TransferOwnership } from "./forms";

export const metadata: Metadata = { title: "Club settings" };

/** Everything about running a club: its name, members and roles, leaving, handing over, deleting. */
export default async function ClubSettingsPage({ params }: PageProps<"/clubs/[clubId]/settings">) {
  const { clubId } = await params;
  const [club, viewer, superlatives, chatOn, membersShare, roomLook, earned] = await Promise.all([getClub(clubId), getViewer(), getClubSuperlatives(clubId), getClubChatOn(clubId), getMembersShare(clubId), getRoomLook(clubId), getMyEarnedKeepsakes()]);
  if (!club || !viewer) notFound();
  const me = club.myRole;
  const openReports = canEditClub(me) ? await countOpenReports(club.id) : 0;
  const others = club.members.filter((m) => m.user_id !== viewer.id);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <PageHeader back={{ href: `/clubs/${club.id}`, label: club.name }} title="Club settings" />

      {canEditClub(me) && (
        <Card>
          <CardHeader>
            <CardTitle>Name and description</CardTitle>
          </CardHeader>
          <CardBody>
            <ClubDetailsForm clubId={club.id} name={club.name} description={club.description} />
          </CardBody>
        </Card>
      )}

      {canEditClub(me) && (
        <Card id="room" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>{ROOM_WORDS.room}</CardTitle>
          </CardHeader>
          <CardBody>
            <ClubRoomForm clubId={club.id} saved={roomLook} keepsakes={roomKeepsakeChoices(earned, roomLook.keepsakes)} />
          </CardBody>
        </Card>
      )}

      {canEditClub(me) && (
        <Card id="look" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>Club look</CardTitle>
          </CardHeader>
          <CardBody>
            <ClubLookForm clubId={club.id} clubName={club.name} saved={club.look} />
          </CardBody>
        </Card>
      )}

      {canEditClub(me) && (
        <Card id="chat" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>Chat</CardTitle>
          </CardHeader>
          <CardBody>
            <ClubChatSwitch clubId={club.id} saved={chatOn} />
          </CardBody>
        </Card>
      )}

      {canEditClub(me) && (
        <Card id="sharing" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>{MEMBERS_SHARE.title}</CardTitle>
          </CardHeader>
          <CardBody>
            <MembersShareSwitch clubId={club.id} saved={membersShare} />
          </CardBody>
        </Card>
      )}

      {canEditClub(me) && (
        <Card id="superlatives" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>Superlatives</CardTitle>
          </CardHeader>
          <CardBody>
            <ClubSuperlativesSwitch clubId={club.id} saved={superlatives.enabled} members={club.members.length} />
          </CardBody>
        </Card>
      )}

      <Card>
        <CardHeader>
          <CardTitle>Members</CardTitle>
          <span className="text-sm text-ink-faint">{club.members.length}</span>
        </CardHeader>
        <CardBody>
          <p className="mb-4 text-sm text-ink-muted">
            Admins invite people, schedule meetings, choose books and look after discussion. {isOwner(me) ? "Only you can make admins." : "The owner makes admins."}
          </p>
          <ul className="flex flex-col divide-y divide-line">
            {club.members.map((m) => {
              const name = m.profile?.display_name ?? "Former member";
              const isMe = m.user_id === viewer.id;
              return (
                <li key={m.user_id} className="flex flex-wrap items-center gap-3 py-3">
                  <PersonLink username={m.profile?.username} className="flex min-w-0 flex-1 items-center gap-3">
                    <Avatar name={name} src={m.profile?.avatar_url} size="sm" />
                    <span className="flex min-w-0 flex-col">
                      <span className="truncate text-sm font-medium">
                        {name}
                        {isMe && <span className="text-ink-faint"> (you)</span>}
                      </span>
                      {m.profile && <span className="truncate text-xs text-ink-faint">@{m.profile.username}</span>}
                    </span>
                  </PersonLink>
                  {m.role !== "member" && <Badge tone={m.role === "owner" ? "accent" : "neutral"} className="capitalize">{m.role}</Badge>}
                  {!isMe && canChangeRole(me, m.role) && (
                    <form action={setMemberRoleAction}>
                      <input type="hidden" name="clubId" value={club.id} />
                      <input type="hidden" name="userId" value={m.user_id} />
                      <input type="hidden" name="role" value={m.role === "admin" ? "member" : "admin"} />
                      <Button type="submit" size="sm" variant="secondary">
                        {m.role === "admin" ? "Make member" : "Make admin"}
                      </Button>
                    </form>
                  )}
                  {!isMe && canRemove(me, m.role) && (
                    <form action={removeMemberAction}>
                      <input type="hidden" name="clubId" value={club.id} />
                      <input type="hidden" name="userId" value={m.user_id} />
                      <Button type="submit" size="sm" variant="ghost" edge="end" className="text-danger" aria-label={`Remove ${name} from the club`}>
                        Remove
                      </Button>
                    </form>
                  )}
                </li>
              );
            })}
          </ul>
        </CardBody>
      </Card>

      {isOwner(me) && others.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle>Hand over the club</CardTitle>
          </CardHeader>
          <CardBody>
            <TransferOwnership
              clubId={club.id}
              members={others.map((m) => ({ id: m.user_id, name: m.profile?.display_name ?? "Former member" }))}
            />
          </CardBody>
        </Card>
      )}

      <Card>
        <CardHeader>
          <CardTitle>{canEditClub(me) ? "Reports" : "Something wrong?"}</CardTitle>
          {openReports > 0 && <span className="text-sm text-ink-faint">{openReports} open</span>}
        </CardHeader>
        <CardBody>
          {canEditClub(me) ? (
            <div className="flex flex-wrap items-center justify-between gap-3">
              <p className="text-sm text-ink-muted">What members reported in this club&apos;s chat, discussions and meetings.</p>
              <ButtonLink href={`/clubs/${club.id}/reports`} size="sm" variant="secondary">
                See reports
              </ButtonLink>
            </div>
          ) : (
            <ReportClub clubId={club.id} />
          )}
        </CardBody>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle>{isOwner(me) ? "Delete the club" : "Leave the club"}</CardTitle>
        </CardHeader>
        <CardBody>
          {canLeave(me) ? <LeaveClub clubId={club.id} clubName={club.name} /> : <DeleteClub clubId={club.id} clubName={club.name} />}
        </CardBody>
      </Card>
    </div>
  );
}
