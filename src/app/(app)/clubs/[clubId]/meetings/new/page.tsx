import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { PageHeader } from "@/components/ui/page-header";
import { getClub } from "@/lib/data";
import { MeetingForm } from "../meeting-form";

export const metadata: Metadata = { title: "Schedule a meeting" };

export default async function NewMeetingPage({ params }: PageProps<"/clubs/[clubId]/meetings/new">) {
  const { clubId } = await params;
  const club = await getClub(clubId);
  if (!club || club.myRole === "member") notFound();
  const current = club.currentBooks.find((cb) => cb.status === "current");

  return (
    <div className="mx-auto max-w-2xl">
      <PageHeader back={{ href: `/clubs/${club.id}`, label: club.name }} title="Schedule a meeting" />
      <MeetingForm
        clubId={club.id}
        books={club.currentBooks.map((cb) => ({ id: cb.id, title: cb.book.title }))}
        values={{
          title: current ? current.book.title : "",
          startsLocal: "",
          timezone: null,
          durationMinutes: 90,
          location: "",
          videoUrl: "",
          notes: "",
          clubBookId: current?.id ?? "",
        }}
      />
    </div>
  );
}
