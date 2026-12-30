import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardBody } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import type { OperatorLending } from "@/domain/book-lending-answers";
import { REPORT_REASONS } from "@/domain/notifications";
import { getOperatorFeedback, getOperatorReports, type OperatorFeedback, type OperatorReport } from "@/lib/data";
import { getOperatorLending } from "@/lib/book-lending";
import { markFeedbackAction, resolveOperatorReportAction, switchClubLendingAction, switchLendingAction } from "./actions";

export const metadata: Metadata = { title: "Reports inbox" };

const when = new Intl.DateTimeFormat("en", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" });

const SUBJECT: Record<OperatorReport["subject_type"], string> = {
  user: "Person",
  comment: "Comment",
  club: "Club",
  meeting: "Meeting",
  quote: "Quote",
  guestbook: "Guestbook note",
  review_reply: "Reply to a review",
  shelf: "Shelf",
  shelf_reply: "Reply under a shelf",
  message: "Message",
  friend_note: "Note between friends",
};

const REMOVE: Partial<Record<OperatorReport["subject_type"], string>> = {
  comment: "Remove comment",
  meeting: "Delete meeting",
  club: "Delete club",
  quote: "Remove quote",
  guestbook: "Remove note",
  review_reply: "Remove reply",
  shelf: "Make it only theirs",
  shelf_reply: "Remove reply",
  message: "Remove message",
  friend_note: "Remove note",
};

/**
 * Every report in the app, for the people who run Book Worms (App Store guideline 1.2:
 * act on reports within 24 hours). Anyone else gets a 404.
 */
export default async function OperatorReportsPage() {
  const [reports, feedback, lending] = await Promise.all([getOperatorReports(), getOperatorFeedback(), getOperatorLending()]);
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
                        <Link href={`/people/${r.target_username}`} className="font-semibold text-accent">
                          {r.target_name} (@{r.target_username})
                        </Link>
                      </>
                    ) : (
                      "The account behind this has been deleted."
                    )}
                  </p>
                  {r.resolution_note && <p className="text-xs text-ink-faint">{r.resolution_note}</p>}
                  {r.status === "open" && (
                    <div className="-ml-3.5 flex flex-wrap">
                      {REMOVE[r.subject_type] && !r.content_gone && (
                        <Resolve id={r.id} action="remove" danger>
                          {REMOVE[r.subject_type]}
                        </Resolve>
                      )}
                      {r.target_user_id && (
                        <Resolve id={r.id} action="suspend" targetId={r.target_user_id} danger>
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
      <FeedbackList notes={feedback ?? []} />
      {lending && <LendingSwitch lending={lending} />}
    </div>
  );
}

/** In-app "Send feedback" notes, unhandled first. */
function FeedbackList({ notes }: { notes: OperatorFeedback[] }) {
  const open = notes.filter((n) => !n.handled_at).length;
  return (
    <section id="feedback" className="mt-12 flex scroll-mt-24 flex-col gap-4">
      <div>
        <h2 className="font-display text-2xl text-ink">Feedback</h2>
        <p className="text-sm text-ink-muted">
          {notes.length === 0
            ? "No notes yet. Readers send them from Settings → Help improve Book Worms."
            : open === 0
              ? "All read."
              : `${open} new. Notes from Send feedback on the website and in the apps.`}
        </p>
      </div>
      <ul className="flex flex-col gap-3">
        {notes.map((n) => (
          <li key={n.id}>
            <Card className={n.handled_at ? "opacity-70" : undefined}>
              <CardBody className="flex flex-col gap-2">
                <div className="flex flex-wrap items-center gap-2 text-sm">
                  <Badge tone={n.handled_at ? "neutral" : "accent"}>{n.source === "testflight" ? "TestFlight" : n.platform === "ios" ? "iPhone" : n.platform === "android" ? "Android" : "Web"}</Badge>
                  <span className="text-ink-faint">
                    {n.sender_username ? (
                      <Link href={`/people/${n.sender_username}`} className="font-semibold text-accent">
                        {n.sender_name ?? n.sender_username}
                      </Link>
                    ) : n.source === "testflight" ? (
                      "A tester"
                    ) : (
                      "A deleted account"
                    )}{" "}
                    · {when.format(new Date(n.created_at))}
                    {[n.screen, n.app_version, n.device].filter(Boolean).map((x) => ` · ${x}`)}
                  </span>
                </div>
                <p className="whitespace-pre-wrap text-ink">{n.body}</p>
                <form action={markFeedbackAction} className="-ml-3.5">
                  <input type="hidden" name="feedbackId" value={n.id} />
                  <input type="hidden" name="handled" value={n.handled_at ? "no" : "yes"} />
                  <Button type="submit" size="sm" variant="ghost">
                    {n.handled_at ? "Mark as new" : "Mark handled"}
                  </Button>
                </form>
              </CardBody>
            </Card>
          </li>
        ))}
      </ul>
    </section>
  );
}

/** Lending book files in clubs: off for everyone, on for every club, or for chosen ones. It takes effect at once, with no app update. */
function LendingSwitch({ lending }: { lending: OperatorLending }) {
  const { is_on: isOn, every_club: everyClub, clubs } = lending;
  const now = !isOn ? "Off for everyone." : everyClub ? "On for every club." : "On for the clubs you chose.";
  const choice = (label: string, on: boolean, every: boolean) =>
    on === isOn && (!on || every === everyClub) ? null : (
      <form action={switchLendingAction}>
        <input type="hidden" name="on" value={on ? "yes" : "no"} />
        <input type="hidden" name="everyClub" value={every ? "yes" : "no"} />
        <Button type="submit" size="sm" variant={on ? "secondary" : "danger"}>
          {label}
        </Button>
      </form>
    );
  return (
    <section id="lending" className="mt-12 flex scroll-mt-24 flex-col gap-4">
      <div>
        <h2 className="font-display text-2xl text-ink">Borrowing book files</h2>
        <p className="text-sm text-ink-muted">
          {now} Members read each other&rsquo;s files straight from the owner&rsquo;s iCloud. {lending.open === 1 ? "1 copy is" : `${lending.open} copies are`} in
          use right now. Turning it off hides the books at once, closes the open ones within seconds, and removes the ones saved
          offline the next time each phone is online.
        </p>
      </div>
      <Card>
        <CardBody className="flex flex-col gap-4">
          <div className="flex flex-wrap gap-2">
            {choice("Turn off for everyone", false, everyClub)}
            {choice("Turn on for every club", true, true)}
            {choice("Only clubs I choose", true, false)}
          </div>
          {isOn && !everyClub && (
            <ul className="flex flex-col divide-y divide-line">
              {clubs.map((club) => (
                <li key={club.id} className="flex items-center justify-between gap-3 py-2">
                  <span className="min-w-0 truncate font-medium">{club.name}</span>
                  <form action={switchClubLendingAction}>
                    <input type="hidden" name="club" value={club.id} />
                    <input type="hidden" name="allowed" value={club.allowed ? "no" : "yes"} />
                    <Button type="submit" size="sm" variant="ghost" edge="end" aria-label={`${club.allowed ? "Turn off" : "Turn on"} for ${club.name}`}>
                      {club.allowed ? "Turn off" : "Turn on"}
                    </Button>
                  </form>
                </li>
              ))}
            </ul>
          )}
        </CardBody>
      </Card>
    </section>
  );
}

function Resolve({
  id,
  action,
  targetId,
  danger,
  children,
}: {
  id: string;
  action: string;
  /** For "suspend": the account shown, so a different one is never suspended. */
  targetId?: string;
  danger?: boolean;
  children: React.ReactNode;
}) {
  const form = (label: React.ReactNode) => (
    <form action={resolveOperatorReportAction}>
      <input type="hidden" name="reportId" value={id} />
      {targetId && <input type="hidden" name="targetId" value={targetId} />}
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
