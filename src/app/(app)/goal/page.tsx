import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { Card, CardBody } from "@/components/ui/card";
import { ButtonLink } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { ClubGoalSummary } from "@/components/club-goal";
import { clubGoalPath } from "@/domain/club-goals";
import { getClubGoals } from "@/lib/club-goals";

export const metadata: Metadata = { title: "Club goal" };

/**
 * bookworms.live/goal: where the App Store event and shared links send people. One club goes
 * straight to its goal; several get a list; none get a way to start or join one.
 */
export default async function GoalPage() {
  const clubs = await getClubGoals();
  if (clubs.length === 1) redirect(clubGoalPath(clubs[0].id));
  const year = clubs.find((c) => c.goal)?.goal?.year ?? (new Date().getUTCMonth() === 11 ? new Date().getUTCFullYear() + 1 : new Date().getUTCFullYear());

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
              <ButtonLink href="/goals" variant="ghost">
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
        {clubs.map((club) => (
          <li key={club.id}>
            <Link href={clubGoalPath(club.id)} className="block h-full rounded-2xl focus-visible:outline-offset-2">
              <Card className="h-full transition-colors hover:border-line-strong">
                <CardBody>
                  <ClubGoalSummary club={club} />
                </CardBody>
              </Card>
            </Link>
          </li>
        ))}
      </ul>
    </>
  );
}
