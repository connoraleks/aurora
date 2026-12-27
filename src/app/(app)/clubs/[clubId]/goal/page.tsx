import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ClubGoalAhead, ClubGoalEditor, ClubGoalProgress } from "@/components/club-goal";
import { Avatar } from "@/components/ui/avatar";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { ProgressBar } from "@/components/ui/progress";
import { CLUB_GOAL_RULES, clubGoalPrompt, clubGoalYearParam } from "@/domain/club-goals";
import { dayKey } from "@/domain/stats";
import { formatCount } from "@/domain/words";
import { getClubGoalScreen } from "@/lib/club-goals";
import { getClub } from "@/lib/data";
import { getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Club goal" };

export default async function ClubGoalPage({ params, searchParams }: PageProps<"/clubs/[clubId]/goal">) {
  const { clubId } = await params;
  const year = clubGoalYearParam((await searchParams).year);
  const [club, shown, viewer, timeZone] = await Promise.all([getClub(clubId), getClubGoalScreen(clubId, year), getViewer(), getViewerTimeZone()]);
  if (!club || !shown) notFound();
  const { goal, next } = shown;
  // A year that is over can be looked at, not changed (set_club_goal).
  const canEdit = goal.can_edit && goal.year >= new Date().getUTCFullYear();
  const today = dayKey(new Date(), timeZone);
  const set = goal.kind && goal.target ? { kind: goal.kind, target: goal.target } : null;
  const unit = goal.kind === "pages" ? "pages" : "books";
  const top = goal.people[0]?.amount ?? 0;

  return (
    <>
      <PageHeader
        back={{ href: `/clubs/${club.id}`, label: club.name }}
        title={`${goal.year} club goal`}
        description={set ? undefined : clubGoalPrompt(goal.year, goal.can_edit)}
      />
      <div className="flex flex-col gap-6">
        <Card>
          <CardBody className="flex flex-col gap-5">
            {set ? (
              <ClubGoalProgress goal={{ ...set, progress: goal.progress, year: goal.year, my_amount: goal.my_amount }} today={today} large />
            ) : !goal.can_edit ? (
              <EmptyState title="No goal yet">Ask your club&apos;s owner or an admin to set one. Your reading will count from January 1.</EmptyState>
            ) : null}
            {canEdit && <ClubGoalEditor clubId={club.id} year={goal.year} members={club.members.length} current={set} />}
            {next && <ClubGoalAhead clubId={club.id} goal={next} members={club.members.length} />}
          </CardBody>
        </Card>

        {set && (
          <Card>
            <CardHeader>
              <CardTitle>Who&apos;s adding to it</CardTitle>
              <span className="text-xs text-ink-faint tabular-nums">
                {goal.contributors} of {goal.members} {goal.members === 1 ? "member" : "members"}
              </span>
            </CardHeader>
            <CardBody className="pt-1">
              {goal.people.length === 0 ? (
                <p className="text-sm text-ink-muted">
                  {goal.progress > 0 ? "Members you can see haven't added to it yet." : "Nobody has added to it yet. Log some reading and you'll be first."}
                </p>
              ) : (
                <ul className="flex flex-col gap-3">
                  {goal.people.map((p) => (
                    <li key={p.id} className="grid grid-cols-[minmax(0,10rem)_1fr_auto] items-center gap-3 text-sm">
                      <Link href={`/people/${p.username}`} className="flex min-w-0 items-center gap-2 hover:text-accent">
                        <Avatar name={p.display_name} src={p.avatar_url} size="sm" />
                        <span className="truncate">{p.id === viewer?.id ? "You" : p.display_name}</span>
                      </Link>
                      <ProgressBar value={top ? (p.amount / top) * 100 : 0} label={`${p.display_name}: ${p.amount} ${unit}`} />
                      <span className="text-right text-xs text-ink-muted tabular-nums">
                        {formatCount(p.amount)} {p.amount === 1 ? unit.slice(0, -1) : unit}
                      </span>
                    </li>
                  ))}
                </ul>
              )}
            </CardBody>
          </Card>
        )}

        <p className="max-w-prose text-sm text-ink-faint">{CLUB_GOAL_RULES}</p>
      </div>
    </>
  );
}
