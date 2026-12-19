import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { formatMeetingTime } from "@/domain/meetings";
import { getClub, getClubMeetings, type MeetingRow } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { RsvpButtons, rsvpCounts } from "./rsvp-buttons";

export const metadata: Metadata = { title: "Meetings" };

function MeetingItem({ m, clubId, viewerId, showRsvp }: { m: MeetingRow; clubId: string; viewerId?: string; showRsvp: boolean }) {
  const mine = m.rsvps.find((r) => r.user_id === viewerId)?.response ?? null;
  return (
    <li className="flex flex-col gap-3 py-4 sm:flex-row sm:items-center sm:justify-between">
      <Link href={`/clubs/${clubId}/meetings/${m.id}`} className="flex flex-col gap-0.5 hover:text-accent">
        <span className="font-medium">{m.title}</span>
        <span className="text-sm text-ink-muted">
          {/* Server renders in the organiser's zone; the detail page shows both. */}
          {formatMeetingTime(m.starts_at, m.timezone, { withZone: true })}
          {m.location ? ` · ${m.location}` : ""}
        </span>
        <span className="text-xs text-ink-faint">{rsvpCounts(m.rsvps)}</span>
      </Link>
      {showRsvp && <RsvpButtons clubId={clubId} meetingId={m.id} mine={mine} />}
    </li>
  );
}

export default async function MeetingsPage({ params }: PageProps<"/clubs/[clubId]/meetings">) {
  const { clubId } = await params;
  const club = await getClub(clubId);
  if (!club) notFound();
  const [{ upcoming, past }, viewer] = await Promise.all([getClubMeetings(clubId), getViewer()]);
  const isAdmin = club.myRole !== "member";

  return (
    <>
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title="Meetings"
        actions={isAdmin && <ButtonLink href={`/clubs/${clubId}/meetings/new`}>Schedule a meeting</ButtonLink>}
      />
      <div className="flex flex-col gap-6">
        <Card>
          <CardHeader>
            <CardTitle>Coming up</CardTitle>
          </CardHeader>
          <CardBody className="pt-1">
            {upcoming.length === 0 ? (
              <EmptyState title="Nothing scheduled">
                {isAdmin ? "Schedule the next meeting and members can RSVP." : "An admin will schedule the next one."}
              </EmptyState>
            ) : (
              <ul className="flex flex-col divide-y divide-line">
                {upcoming.map((m) => (
                  <MeetingItem key={m.id} m={m} clubId={clubId} viewerId={viewer?.id} showRsvp />
                ))}
              </ul>
            )}
          </CardBody>
        </Card>
        {past.length > 0 && (
          <Card>
            <CardHeader>
              <CardTitle>Past meetings</CardTitle>
            </CardHeader>
            <CardBody className="pt-1">
              <ul className="flex flex-col divide-y divide-line">
                {past.map((m) => (
                  <MeetingItem key={m.id} m={m} clubId={clubId} viewerId={viewer?.id} showRsvp={false} />
                ))}
              </ul>
            </CardBody>
          </Card>
        )}
      </div>
    </>
  );
}
