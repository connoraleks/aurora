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
 * straight to its goal; several get a list; none get their own goal beside starting or joining a club.
 */
export default async function GoalPage() {
  const clubs = await getClubGoals();
  if (clubs.length === 1) redirect(clubGoalPath(clubs[0].id));
  const year = clubs.find((c) => c.goal)?.goal?.year ?? (new Date().getUTCMonth() === 11 ? new Date().getUTCFullYear() + 1 : new Date().getUTCFullYear());

  if (clubs.length === 0) {
    return (
      <>
        <PageHeader eyebrow="Reading goal" title={`How much will you read in ${year}?`} />
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <Card>
            <CardBody className="flex h-full flex-col items-start gap-4">
              <h2 className="font-display text-xl font-semibold text-ink">Your goal</h2>
              <p className="text-ink-muted">Pick a number of books, pages or hours. Every format counts.</p>
              <ButtonLink href="/goals" className="mt-auto">
                Set my goal
              </ButtonLink>
            </CardBody>
          </Card>
          <Card>
            <CardBody className="flex h-full flex-col items-start gap-4">
              <h2 className="font-display text-xl font-semibold text-ink">A club goal</h2>
              <p className="text-ink-muted">
                What members read adds up to one number. Start a club or join one, then set it from the club page.
              </p>
              <div className="mt-auto flex flex-wrap gap-2">
                <ButtonLink href="/clubs/new" variant="secondary">
                  Start a club
                </ButtonLink>
                <ButtonLink href="/clubs" variant="ghost">
                  Join with a code
                </ButtonLink>
              </div>
            </CardBody>
          </Card>
        </div>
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
