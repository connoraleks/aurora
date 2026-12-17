import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Card, CardBody } from "@/components/ui/card";
import { ButtonLink } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { ProgressBar } from "@/components/ui/progress";
import { clubGoalFraction, clubGoalPath, clubGoalProgress, clubGoalTitle } from "@/domain/club-goals";
import { getClubGoal } from "@/lib/club-goals";
import { getMyClubs } from "@/lib/data";

export const metadata: Metadata = { title: "Club goal" };

/**
 * bookworms.live/goal: where the App Store event and shared links send people. One club goes
 * straight to its goal; several get a list; none get a way to start or join one.
 */
export default async function GoalPage() {
  const clubs = await getMyClubs();
  if (clubs.length === 1) redirect(clubGoalPath(clubs[0].id));
  const goals = await Promise.all(clubs.map((c) => getClubGoal(c.id)));
  const year = goals.find(Boolean)?.year ?? (new Date().getUTCMonth() === 11 ? new Date().getUTCFullYear() + 1 : new Date().getUTCFullYear());

  if (clubs.length === 0) {
    return (
      <>
        <PageHeader
          eyebrow="Club goal"
          title={`Read ${year} together`}
          description={`A club picks a number of books or pages for ${year}, and everyone's reading adds to it, whatever the format.`}
        />
        <Card>
          <CardBody className="flex flex-col gap-4">
            <p className="text-ink-muted">Start a club with your reading friends, or join one with an invite link. Then set the goal from the club page.</p>
            <div className="flex flex-wrap gap-2">
              <ButtonLink href="/clubs/new">Start a club</ButtonLink>
              <ButtonLink href="/clubs" variant="secondary">
                Join with a code
              </ButtonLink>
              <ButtonLink href="/stats" variant="ghost">
                Set a personal goal
              </ButtonLink>
            </div>
          </CardBody>
        </Card>
      </>
    );
  }

  return (
    <>
      <PageHeader eyebrow="Club goal" title={`Read ${year} together`} description="Pick a club to see its goal." />
      <ul className="grid grid-cols-1 gap-4 sm:grid-cols-2">
        {clubs.map((club, i) => {
          const goal = goals[i];
          const set = goal?.kind && goal.target ? { kind: goal.kind, target: goal.target, year: goal.year, progress: goal.progress } : null;
          return (
            <li key={club.id}>
              <Link href={clubGoalPath(club.id)} className="block h-full rounded-2xl focus-visible:outline-offset-2">
                <Card className="h-full transition-colors hover:border-line-strong">
                  <CardBody className="flex flex-col gap-2">
                    <span className="font-display text-xl font-semibold text-ink">{club.name}</span>
                    {set ? (
                      <>
                        <span className="text-sm text-ink-muted">{clubGoalTitle(set)}</span>
                        <ProgressBar value={clubGoalFraction(set) * 100} label={`${club.name}: ${clubGoalProgress(set)}`} />
                        <span className="text-xs text-ink-faint tabular-nums">{clubGoalProgress(set)}</span>
                      </>
                    ) : (
                      <span className="text-sm text-ink-muted">{goal?.can_edit ? "No goal yet. Set one." : "No goal yet"}</span>
                    )}
                  </CardBody>
                </Card>
              </Link>
            </li>
          );
        })}
      </ul>
    </>
  );
}
