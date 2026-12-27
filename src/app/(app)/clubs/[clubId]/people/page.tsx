import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ClubSuperlativesCard } from "@/components/club-superlatives";
import { Leaderboard, type RacePerson } from "@/components/race-line";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { getClubInviteOptions, getClubPendingInvites } from "@/lib/club-invites";
import { getClubSuperlatives } from "@/lib/club-superlatives";
import { getClub, getClubLeaderboard } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";
import { InvitePanel } from "../invite-panel";

export const metadata: Metadata = { title: "Club members" };

/**
 * A club's people, one tap from the club page's "People" row: its titles, this week's
 * leaderboard, the members, and (for admins) inviting more.
 */
export default async function ClubPeoplePage({ params }: PageProps<"/clubs/[clubId]/people">) {
  const { clubId } = await params;
  const club = await getClub(clubId);
  if (!club) notFound();
  const isAdmin = club.myRole !== "member";
  const [viewer, timeZone, board, superlatives, inviteFriends, pendingInvites] = await Promise.all([
    getViewer(),
    getViewerTimeZone(),
    getViewerTimeZone().then((tz) => getClubLeaderboard(club.id, tz)),
    getClubSuperlatives(club.id),
    isAdmin ? getClubInviteOptions(club.id) : Promise.resolve([]),
    isAdmin ? getClubPendingInvites(club.id) : Promise.resolve([]),
  ]);
  const people = new Map<string, RacePerson>(
    club.members
      .filter((m) => m.profile)
      .map((m) => [
        m.user_id,
        {
          id: m.user_id,
          username: m.profile!.username,
          display_name: m.profile!.display_name,
          avatar_url: m.profile!.avatar_url,
        },
      ]),
  );

  return (
    <>
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title="People"
        description={`${club.members.length} ${club.members.length === 1 ? "member" : "members"}`}
      />
      <div className="flex flex-col gap-8">
        {superlatives.enabled && (
          <ClubSuperlativesCard state={superlatives} people={people} viewerId={viewer?.id ?? null} clubId={club.id} />
        )}
        <div className="grid grid-cols-1 gap-6 lg:grid-cols-2 lg:items-start">
          <Card>
            <CardHeader>
              <CardTitle>Members</CardTitle>
              {isAdmin && (
                <Link href={`/clubs/${club.id}/settings`} className="tap-target text-sm text-ink-muted hover:text-ink">
                  Manage
                </Link>
              )}
            </CardHeader>
            <CardBody>
              <ul className="flex flex-col gap-3">
                {club.members.map((m) => {
                  const name = m.profile?.display_name ?? "Former member";
                  return (
                    <li key={m.user_id} className="flex items-center gap-3">
                      <Link
                        href={m.profile ? `/people/${m.profile.username}` : "#"}
                        className="flex min-w-0 flex-1 items-center gap-3 hover:text-accent"
                      >
                        <Avatar name={name} src={m.profile?.avatar_url} size="sm" />
                        <span className="flex min-w-0 flex-col">
                          <span className="truncate text-sm font-medium">{name}</span>
                          {m.profile && <span className="truncate text-xs text-ink-faint">@{m.profile.username}</span>}
                        </span>
                      </Link>
                      {m.role !== "member" && (
                        <Badge tone={m.role === "owner" ? "accent" : "neutral"} className="capitalize">
                          {m.role}
                        </Badge>
                      )}
                    </li>
                  );
                })}
              </ul>
            </CardBody>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle>Leaderboard</CardTitle>
              <span className="text-xs text-ink-faint">This week</span>
            </CardHeader>
            <CardBody className="pt-1">
              <Leaderboard rows={board} people={people} viewerId={viewer?.id ?? null} />
            </CardBody>
          </Card>
        </div>
        {!superlatives.enabled && (
          <ClubSuperlativesCard state={superlatives} people={people} viewerId={viewer?.id ?? null} clubId={club.id} />
        )}
        {isAdmin && (
          // id="invite": Home's "Invite your club" button and the club's ••• menu land here.
          <div id="invite" className="scroll-mt-24">
            <InvitePanel
              clubId={club.id}
              invites={club.invites}
              canGrantAdmin={club.myRole === "owner"}
              friends={inviteFriends}
              pending={pendingInvites}
              timeZone={timeZone}
            />
          </div>
        )}
      </div>
    </>
  );
}
