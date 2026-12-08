import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { Avatar } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { BookCover } from "@/components/ui/book-cover";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { getClub } from "@/lib/data";
import { InvitePanel } from "./invite-panel";

export const metadata: Metadata = { title: "Club" };

function formatMeeting(startsAt: string, timeZone: string) {
  return new Intl.DateTimeFormat("en", { dateStyle: "medium", timeStyle: "short", timeZone }).format(new Date(startsAt));
}

export default async function ClubPage({ params }: PageProps<"/clubs/[clubId]">) {
  const { clubId } = await params;
  const club = await getClub(clubId);
  if (!club) notFound();
  const isAdmin = club.myRole !== "member";

  return (
    <>
      <PageHeader eyebrow="Club" title={club.name} description={club.description} />

      <div className="grid gap-6 lg:grid-cols-[2fr_1fr]">
        <div className="flex flex-col gap-6">
          <Card>
            <CardHeader>
              <CardTitle>Reading now</CardTitle>
            </CardHeader>
            <CardBody>
              {club.currentBooks.length === 0 ? (
                <EmptyState title="No book picked yet">Choosing the next read arrives with the voting feature.</EmptyState>
              ) : (
                <ul className="flex flex-col gap-4">
                  {club.currentBooks.map((cb) => (
                    <li key={cb.id} className="flex gap-4">
                      <BookCover title={cb.book.title} authors={cb.book.authors} src={cb.book.cover_url} className="w-16" />
                      <div className="flex flex-col gap-1">
                        <span className="font-display text-lg font-semibold">{cb.book.title}</span>
                        <span className="text-sm text-ink-muted">{cb.book.authors.join(", ")}</span>
                        <Badge tone={cb.status === "current" ? "accent" : "neutral"} className="self-start">
                          {cb.status === "current" ? "Reading now" : "Up next"}
                        </Badge>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </CardBody>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle>Upcoming meetings</CardTitle>
            </CardHeader>
            <CardBody>
              {club.meetings.length === 0 ? (
                <EmptyState title="Nothing scheduled">Meeting scheduling and RSVPs are next on the list.</EmptyState>
              ) : (
                <ul className="flex flex-col divide-y divide-line">
                  {club.meetings.map((m) => (
                    <li key={m.id} className="flex flex-col gap-0.5 py-3">
                      <span className="font-medium">{m.title}</span>
                      <span className="text-sm text-ink-muted">
                        {formatMeeting(m.starts_at, m.timezone)}
                        {m.location ? ` · ${m.location}` : ""}
                      </span>
                    </li>
                  ))}
                </ul>
              )}
            </CardBody>
          </Card>
        </div>

        <div className="flex flex-col gap-6">
          <Card>
            <CardHeader>
              <CardTitle>Members</CardTitle>
              <span className="text-sm text-ink-faint">{club.members.length}</span>
            </CardHeader>
            <CardBody>
              <ul className="flex flex-col gap-3">
                {club.members.map((m) => {
                  const name = m.profile?.display_name ?? "Former member";
                  return (
                    <li key={m.user_id} className="flex items-center gap-3">
                      <Avatar name={name} src={m.profile?.avatar_url} size="sm" />
                      <span className="flex min-w-0 flex-col">
                        <span className="truncate text-sm font-medium">{name}</span>
                        {m.profile && <span className="truncate text-xs text-ink-faint">@{m.profile.username}</span>}
                      </span>
                      {m.role !== "member" && (
                        <Badge tone={m.role === "owner" ? "accent" : "neutral"} className="ml-auto">
                          {m.role}
                        </Badge>
                      )}
                    </li>
                  );
                })}
              </ul>
            </CardBody>
          </Card>

          {isAdmin && <InvitePanel clubId={club.id} invites={club.invites} canGrantAdmin={club.myRole === "owner"} />}
        </div>
      </div>
    </>
  );
}
