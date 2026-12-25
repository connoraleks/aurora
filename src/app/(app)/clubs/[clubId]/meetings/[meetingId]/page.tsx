import { Fragment } from "react";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { LocalTime } from "@/components/local-time";
import { PersonLink } from "@/components/person-link";
import { ReportButton } from "@/components/report-button";
import { Avatar } from "@/components/ui/avatar";
import { buttonClasses, ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { formatMeetingTime, googleCalendarUrl, isMeetingOver } from "@/domain/meetings";
import { getClub, getMeeting, type RsvpResponse } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { RsvpButtons } from "../rsvp-buttons";

export const metadata: Metadata = { title: "Meeting" };

const GROUPS: { response: RsvpResponse; label: string }[] = [
  { response: "going", label: "Going" },
  { response: "maybe", label: "Maybe" },
  { response: "not_going", label: "Can't make it" },
];

export default async function MeetingPage({ params }: PageProps<"/clubs/[clubId]/meetings/[meetingId]">) {
  const { clubId, meetingId } = await params;
  const [club, meeting, viewer] = await Promise.all([getClub(clubId), getMeeting(meetingId), getViewer()]);
  if (!club || !meeting || meeting.club_id !== club.id) notFound();
  const isAdmin = club.myRole !== "member";
  const mine = meeting.rsvps.find((r) => r.user_id === viewer?.id)?.response ?? null;
  const isPast = isMeetingOver(meeting);
  const unanswered = club.members.filter((m) => !meeting.rsvps.some((r) => r.user_id === m.user_id));
  const google = googleCalendarUrl({
    id: meeting.id,
    title: meeting.title,
    startsAt: meeting.starts_at,
    endsAt: meeting.ends_at,
    location: meeting.location,
    videoUrl: meeting.video_url,
    notes: meeting.notes,
    clubName: club.name,
    url: null,
    updatedAt: meeting.updated_at,
  });

  return (
    <>
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title={meeting.title}
        actions={
          isAdmin && (
            <ButtonLink href={`/clubs/${club.id}/meetings/${meeting.id}/edit`} variant="secondary">
              Edit
            </ButtonLink>
          )
        }
      />
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[2fr_1fr]">
        <Card>
          <CardBody className="flex flex-col gap-5">
            <div className="flex flex-col gap-1">
              <span className="font-display text-xl font-semibold">
                {formatMeetingTime(meeting.starts_at, meeting.timezone, { withZone: true })}
              </span>
              <LocalTime iso={meeting.starts_at} organiserZone={meeting.timezone} />
            </div>
            {meeting.location && <p>{meeting.location}</p>}
            {meeting.video_url && (
              <a href={meeting.video_url} target="_blank" rel="noopener noreferrer" className="font-semibold text-accent underline-offset-2 hover:underline">
                Join the video call
              </a>
            )}
            {meeting.club_book && (
              <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
                <p className="text-sm text-ink-muted">
                  Discussing{" "}
                  <Link href={`/books/${meeting.club_book.book.id}`} className="font-medium text-ink hover:text-accent">
                    {meeting.club_book.book.title}
                  </Link>
                </p>
                <ButtonLink href={`/clubs/${club.id}/books/${meeting.club_book_id}`} variant="secondary" size="sm">
                  Discussion
                </ButtonLink>
              </div>
            )}
            {meeting.notes && <p className="whitespace-pre-line text-ink-muted">{meeting.notes}</p>}

            {!isPast && (
              <div className="flex flex-col gap-2 border-t border-line pt-5">
                <span className="text-sm font-medium">Are you coming?</span>
                <RsvpButtons clubId={club.id} meetingId={meeting.id} mine={mine} />
              </div>
            )}

            <div className="flex flex-wrap gap-2 border-t border-line pt-5">
              {/* A plain link: the browser downloads the file and hands it to the calendar app. */}
              <a href={`/clubs/${club.id}/meetings/${meeting.id}/ics`} className={buttonClasses({ variant: "secondary", size: "sm" })}>
                Add to calendar (.ics)
              </a>
              <a href={google} target="_blank" rel="noopener noreferrer" className={buttonClasses({ variant: "ghost", size: "sm" })}>
                Google Calendar
              </a>
              {!isAdmin && <ReportButton subjectType="meeting" subjectId={meeting.id} />}
            </div>
          </CardBody>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>Who&apos;s coming</CardTitle>
          </CardHeader>
          <CardBody className="flex flex-col gap-5">
            {GROUPS.map(({ response, label }) => {
              const people = meeting.rsvps.filter((r) => r.response === response);
              if (people.length === 0) return null;
              return (
                <div key={response} className="flex flex-col gap-2">
                  <h3 className="text-sm font-semibold text-ink-muted">
                    {label} · {people.length}
                  </h3>
                  <ul className="flex flex-col gap-2">
                    {people.map((r) => (
                      <li key={r.user_id} className="text-sm">
                        <PersonLink username={r.profile?.username} className="inline-flex max-w-full items-center gap-2">
                          <Avatar name={r.profile?.display_name ?? "Member"} src={r.profile?.avatar_url} size="sm" />
                          <span className="truncate">{r.profile?.display_name ?? "Member"}</span>
                        </PersonLink>
                      </li>
                    ))}
                  </ul>
                </div>
              );
            })}
            {unanswered.length > 0 && (
              <p className="text-sm text-ink-faint">
                No answer yet:{" "}
                {unanswered.map((m, i) => (
                  <Fragment key={m.user_id}>
                    {i > 0 && ", "}
                    <PersonLink username={m.profile?.username} className="tap-target">
                      {m.profile?.display_name ?? "Member"}
                    </PersonLink>
                  </Fragment>
                ))}
              </p>
            )}
          </CardBody>
        </Card>
      </div>
    </>
  );
}
