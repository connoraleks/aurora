import type { Metadata } from "next";
import Link from "next/link";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { ButtonLink } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { ClubGoalSummary } from "@/components/club-goal";
import { DailyGoal } from "@/components/daily-goal";
import { ReadingGoal } from "@/components/reading-goal";
import { clubGoalPath } from "@/domain/club-goals";
import { getClubGoals } from "@/lib/club-goals";
import { getMyProfile } from "@/lib/data";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Goals" };

/**
 * Everything you're aiming for, in one place: the year, every day, and your clubs. The one page
 * where goals are set; Home and your profile show them and lead here. The iPhone app has the same
 * page (ios/Aurora/Goals/GoalsView.swift). A club's own goal page is /clubs/[id]/goal.
 */
export default async function GoalsPage() {
  const viewer = await getViewer();
  if (!viewer) return null;
  const [supabase, timeZone] = await Promise.all([createClient(), getViewerTimeZone()]);
  const [profile, stats, clubs] = await Promise.all([
    getMyProfile(),
    loadReadingStats(supabase, viewer.id, timeZone),
    getClubGoals(),
  ]);

  return (
    <>
      <PageHeader back={{ href: profile ? `/people/${profile.username}` : "/home", label: "You" }} title="Goals" />
      <div className="grid grid-cols-1 items-start gap-6 lg:grid-cols-2">
        <Card>
          <CardHeader>
            {/* In December with no goal this year, the card is about next year's. */}
            <CardTitle>{!stats.yearGoal && stats.upcomingGoal ? "Next year" : "This year"}</CardTitle>
          </CardHeader>
          <CardBody>
            <ReadingGoal year={stats.year.year} pace={stats.yearGoal} upcoming={stats.upcomingGoal} />
          </CardBody>
        </Card>

        <Card className="lg:row-span-2">
          <CardHeader>
            <CardTitle>Every day</CardTitle>
          </CardHeader>
          <CardBody>
            <DailyGoal
              rings={stats.rings}
              days={stats.lastSevenDays}
              pages={stats.dailyGoal}
              unit={stats.dailyGoalUnit}
              minutes={stats.dailyGoalMinutes}
              weekDays={stats.weekDaysGoal}
            />
          </CardBody>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle>With your clubs</CardTitle>
          </CardHeader>
          <CardBody>
            {clubs.length > 0 ? (
              <ul className="flex flex-col divide-y divide-line">
                {clubs.map((club) => (
                  <li key={club.id} className="py-4 first:pt-0 last:pb-0">
                    <Link href={clubGoalPath(club.id)} className="-mx-2 -my-1 block rounded-xl px-2 py-1 hover:bg-surface-sunken">
                      <ClubGoalSummary club={club} />
                    </Link>
                  </li>
                ))}
              </ul>
            ) : (
              <div className="flex flex-col items-start gap-3">
                <p className="text-sm text-ink-muted">
                  A club can pick a number of books or pages for the year, and everyone&apos;s reading adds to it.
                </p>
                <ButtonLink href="/clubs" size="sm" variant="secondary">
                  Start or join a club
                </ButtonLink>
              </div>
            )}
          </CardBody>
        </Card>
      </div>
    </>
  );
}
