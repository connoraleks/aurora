import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { REPORT_REASONS as REASON } from "@/domain/notifications";
import { getClub, getClubReports } from "@/lib/data";
import { resolveReportAction } from "../../../friends/actions";

export const metadata: Metadata = { title: "Reports" };

const when = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

export default async function ReportsPage({ params }: PageProps<"/clubs/[clubId]/reports">) {
  const { clubId } = await params;
  const club = await getClub(clubId);
  if (!club || club.myRole === "member") notFound();
  const { reports, comments, messages } = await getClubReports(clubId);

  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title="Reports"
        description="Reports members made about messages, comments and meetings in this club. Reports about people or whole clubs go to the Book Worms team."
      />
      {reports.length === 0 ? (
        <EmptyState title="All clear">Nothing has been reported.</EmptyState>
      ) : (
        <ul className="flex flex-col gap-4">
          {reports.map((r) => {
            const comment = r.subject_type === "comment" ? comments.get(r.subject_id) : undefined;
            const message = messages.get(r.id);
            return (
              <li key={r.id}>
                <Card className={r.status === "open" ? undefined : "opacity-70"}>
                  <CardBody className="flex flex-col gap-3">
                    <div className="flex flex-wrap items-center gap-2 text-sm">
                      <Badge tone={r.status === "open" ? "danger" : "neutral"}>
                        {r.status === "open" ? "Open" : r.status === "actioned" ? "Handled" : "Dismissed"}
                      </Badge>
                      <span className="font-medium">{REASON[r.reason] ?? r.reason}</span>
                      <span className="text-ink-faint">
                        {r.subject_type} · by {r.reporter?.display_name ?? "a member"} · {when.format(new Date(r.created_at))}
                      </span>
                    </div>
                    {r.details && <p className="text-sm text-ink-muted">“{r.details}”</p>}
                    {comment ? (
                      <blockquote className="rounded-md border-l-2 border-line-strong bg-surface-sunken px-3 py-2 text-sm">
                        <span className="font-medium">{comment.author?.display_name ?? "Former member"}:</span>{" "}
                        {comment.deleted_at ? <em>deleted</em> : comment.body}
                        {comment.hidden_at && <Badge className="ml-2">hidden</Badge>}
                        <Link href={`/clubs/${club.id}/books/${comment.club_book_id}`} className="ml-2 text-xs font-semibold text-accent">
                          Open discussion
                        </Link>
                      </blockquote>
                    ) : message ? (
                      // As it was when it was reported, even if its writer took it back since.
                      <blockquote className="rounded-md border-l-2 border-line-strong bg-surface-sunken px-3 py-2 text-sm">
                        <span className="font-medium">{message.author_name}:</span> {message.body}
                        {message.gone ? <Badge className="ml-2">deleted since</Badge> : message.hidden && <Badge className="ml-2">hidden</Badge>}
                      </blockquote>
                    ) : r.subject_type === "comment" ? (
                      <p className="text-xs text-ink-faint">You can&apos;t see this comment yet: it&apos;s past where you are in the book.</p>
                    ) : r.subject_type === "meeting" ? (
                      <Link href={`/clubs/${club.id}/meetings/${r.subject_id}`} className="text-sm font-semibold text-accent">
                        Open meeting
                      </Link>
                    ) : null}
                    {r.status === "open" && (
                      <div className="-ml-3.5 flex flex-wrap">
                        {comment && !comment.hidden_at && !comment.deleted_at && (
                          <form action={resolveReportAction}>
                            <input type="hidden" name="clubId" value={club.id} />
                            <input type="hidden" name="reportId" value={r.id} />
                            <input type="hidden" name="status" value="actioned" />
                            <input type="hidden" name="hideCommentId" value={comment.id} />
                            <Button type="submit" size="sm" variant="ghost" className="text-danger">
                              Hide comment
                            </Button>
                          </form>
                        )}
                        {message && !message.hidden && !message.gone && (
                          <form action={resolveReportAction}>
                            <input type="hidden" name="clubId" value={club.id} />
                            <input type="hidden" name="reportId" value={r.id} />
                            <input type="hidden" name="status" value="actioned" />
                            <input type="hidden" name="hideMessageId" value={message.message_id} />
                            <Button type="submit" size="sm" variant="ghost" className="text-danger">
                              Hide message
                            </Button>
                          </form>
                        )}
                        <form action={resolveReportAction}>
                          <input type="hidden" name="clubId" value={club.id} />
                          <input type="hidden" name="reportId" value={r.id} />
                          <input type="hidden" name="status" value="actioned" />
                          <Button type="submit" size="sm" variant="ghost">
                            Mark handled
                          </Button>
                        </form>
                        <form action={resolveReportAction}>
                          <input type="hidden" name="clubId" value={club.id} />
                          <input type="hidden" name="reportId" value={r.id} />
                          <input type="hidden" name="status" value="dismissed" />
                          <Button type="submit" size="sm" variant="ghost">
                            Dismiss
                          </Button>
                        </form>
                      </div>
                    )}
                  </CardBody>
                </Card>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
