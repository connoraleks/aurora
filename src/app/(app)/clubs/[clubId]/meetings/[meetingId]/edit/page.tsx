import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { Button } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { utcToZonedLocal } from "@/domain/meetings";
import { getClub, getMeeting } from "@/lib/data";
import { deleteMeetingAction } from "../../actions";
import { MeetingForm } from "../../meeting-form";

export const metadata: Metadata = { title: "Edit meeting" };

export default async function EditMeetingPage({ params }: PageProps<"/clubs/[clubId]/meetings/[meetingId]/edit">) {
  const { clubId, meetingId } = await params;
  const [club, meeting] = await Promise.all([getClub(clubId), getMeeting(meetingId)]);
  if (!club || !meeting || meeting.club_id !== club.id || club.myRole === "member") notFound();
  const minutes = meeting.ends_at
    ? Math.round((new Date(meeting.ends_at).getTime() - new Date(meeting.starts_at).getTime()) / 60_000)
    : 90;

  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader back={{ href: `/clubs/${club.id}/meetings/${meeting.id}`, label: meeting.title }} title="Edit meeting" />
      <MeetingForm
        clubId={club.id}
        books={club.currentBooks.map((cb) => ({ id: cb.id, title: cb.book.title }))}
        values={{
          meetingId: meeting.id,
          title: meeting.title,
          startsLocal: utcToZonedLocal(meeting.starts_at, meeting.timezone),
          timezone: meeting.timezone,
          durationMinutes: [60, 90, 120, 180].includes(minutes) ? minutes : 90,
          location: meeting.location ?? "",
          videoUrl: meeting.video_url ?? "",
          notes: meeting.notes ?? "",
          clubBookId: meeting.club_book_id ?? "",
        }}
      />
      <form action={deleteMeetingAction} className="mt-10 border-t border-line pt-6">
        <input type="hidden" name="clubId" value={club.id} />
        <input type="hidden" name="meetingId" value={meeting.id} />
        <Button type="submit" variant="danger" size="sm">
          Cancel this meeting
        </Button>
      </form>
    </div>
  );
}
