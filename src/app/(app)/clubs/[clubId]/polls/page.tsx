import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { PollCard } from "@/components/poll-card";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { getClub, getPolls } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { NewPollForm } from "./new-poll-form";
import { z } from "zod";

export const metadata: Metadata = { title: "Polls" };

export default async function PollsPage({ params }: PageProps<"/clubs/[clubId]/polls">) {
  const { clubId } = await params;
  // A malformed id would make the list queries throw (500) before the club check runs.
  if (!z.uuid().safeParse(clubId).success) notFound();
  const [club, polls, viewer] = await Promise.all([getClub(clubId), getPolls(clubId, 50), getViewer()]);
  if (!club || !viewer) notFound();
  const isAdmin = club.myRole !== "member";

  return (
    <>
      <PageHeader back={{ href: `/clubs/${club.id}`, label: club.name }} title="Polls" description="Quick questions for the club: dates, snacks, what to read after this." />
      <div className="grid grid-cols-1 gap-6 lg:grid-cols-[2fr_1fr]">
        <div className="flex flex-col gap-4">
          {polls.length === 0 ? (
            <p className="text-sm text-ink-muted">No polls yet.</p>
          ) : (
            polls.map((poll) => (
              <Card key={poll.id}>
                <CardBody>
                  <PollCard poll={poll} clubId={club.id} viewerId={viewer.id} canManage={isAdmin || poll.created_by === viewer.id} />
                </CardBody>
              </Card>
            ))
          )}
        </div>
        <Card id="new" className="scroll-mt-24 self-start">
          <CardHeader>
            <CardTitle>New poll</CardTitle>
          </CardHeader>
          <CardBody>
            <NewPollForm clubId={club.id} />
          </CardBody>
        </Card>
      </div>
    </>
  );
}
