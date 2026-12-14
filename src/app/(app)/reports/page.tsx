import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { REPORT_REASONS } from "@/domain/notifications";
import { getOperatorReports, type OperatorReport } from "@/lib/data";
import { resolveOperatorReportAction } from "./actions";

export const metadata: Metadata = { title: "Reports inbox" };

const when = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

const SUBJECT: Record<OperatorReport["subject_type"], string> = {
  user: "Person",
  comment: "Comment",
  club: "Club",
  meeting: "Meeting",
  quote: "Quote",
};

const REMOVE: Partial<Record<OperatorReport["subject_type"], string>> = {
  comment: "Remove comment",
  meeting: "Delete meeting",
  club: "Delete club",
  quote: "Remove quote",
};

/**
 * Every report in the app, for the people who run Book Worms (App Store guideline 1.2:
 * act on reports within 24 hours). Anyone else gets a 404.
 */
export default async function OperatorReportsPage() {
  const reports = await getOperatorReports();
  if (!reports) notFound();
  const open = reports.filter((r) => r.status === "open").length;

  return (
    <div className="mx-auto max-w-3xl">
      <PageHeader
        eyebrow="Running Book Worms"
        title="Reports inbox"
        description={
          open === 0
            ? "Nothing waiting. New reports arrive here, by push and by email."
            : `${open} waiting. Apple expects reports to be dealt with within 24 hours.`
        }
      />
      {reports.length === 0 ? (
        <EmptyState title="All clear">Nobody has reported anything.</EmptyState>
      ) : (
        <ul className="flex flex-col gap-4">
          {reports.map((r) => (
            <li key={r.id}>
              <Card className={r.status === "open" ? undefined : "opacity-70"}>
                <CardBody className="flex flex-col gap-3">
                  <div className="flex flex-wrap items-center gap-2 text-sm">
                    <Badge tone={r.status === "open" ? "danger" : "neutral"}>{r.status}</Badge>
                    <span className="font-medium">
                      {SUBJECT[r.subject_type]} · {REPORT_REASONS[r.reason] ?? r.reason}
                    </span>
                    <span className="text-ink-faint">
                      by {r.reporter_name ?? "a deleted account"} · {when.format(new Date(r.created_at))}
                      {r.club_name ? ` · ${r.club_name}` : ""}
                    </span>
                  </div>
                  {r.details && <p className="text-sm text-ink-muted">“{r.details}”</p>}
                  <blockquote className="rounded-md border-l-2 border-line-strong bg-surface-sunken px-3 py-2 text-sm">
                    {r.content_gone ? <em>Already removed</em> : (r.content ?? <em>Nothing to show</em>)}
                  </blockquote>
                  <p className="text-sm text-ink-muted">
                    {r.target_user_id ? (
                      <>
                        Responsible:{" "}
                        <Link href={`/people/${r.target_username}`} className="text-accent">
                          {r.target_name} (@{r.target_username})
                        </Link>
                      </>
                    ) : (
                      "The account behind this has been deleted."
                    )}
                  </p>
                  {r.resolution_note && <p className="text-xs text-ink-faint">{r.resolution_note}</p>}
                  {r.status === "open" && (
                    <div className="-ml-3 flex flex-wrap">
                      {REMOVE[r.subject_type] && !r.content_gone && (
                        <Resolve id={r.id} action="remove" danger>
                          {REMOVE[r.subject_type]}
                        </Resolve>
                      )}
                      {r.target_user_id && (
                        <Resolve id={r.id} action="suspend" danger>
                          Suspend account
                        </Resolve>
                      )}
                      <Resolve id={r.id} action="handled">
                        Mark handled
                      </Resolve>
                      <Resolve id={r.id} action="dismiss">
                        Dismiss
                      </Resolve>
                    </div>
                  )}
                </CardBody>
              </Card>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Resolve({ id, action, danger, children }: { id: string; action: string; danger?: boolean; children: React.ReactNode }) {
  const form = (label: React.ReactNode) => (
    <form action={resolveOperatorReportAction}>
      <input type="hidden" name="reportId" value={id} />
      <input type="hidden" name="action" value={action} />
      <Button type="submit" size="sm" variant="ghost" className={danger ? "text-danger" : undefined}>
        {label}
      </Button>
    </form>
  );
  if (!danger) return form(children);
  // Removing and suspending can't be undone, so they take a second tap.
  return (
    <details className="group">
      <summary className="cursor-pointer list-none rounded-full px-3 py-1.5 text-sm font-medium text-danger group-open:hidden [&::-webkit-details-marker]:hidden">
        {children}
      </summary>
      <div className="flex items-center">
        {form(<>Yes: {children}</>)}
        <span className="text-xs text-ink-faint">This can&apos;t be undone.</span>
      </div>
    </details>
  );
}
