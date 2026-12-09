import type { Metadata } from "next";
import Link from "next/link";
import { Badge } from "@/components/ui/badge";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { ShelfItem } from "@/components/shelf-item";
import { ReadingGoal } from "@/components/reading-goal";
import { WeekBars, describeAmount, streakText } from "@/components/stats";
import { getMyClubs, getMyProfile, getMyShelf } from "@/lib/data";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Home" };

function greeting() {
  const h = new Date().getHours();
  return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening";
}

export default async function HomePage() {
  const [profile, clubs, shelf, viewer, supabase, timeZone] = await Promise.all([
    getMyProfile(),
    getMyClubs(),
    getMyShelf(),
    getViewer(),
    createClient(),
    getViewerTimeZone(),
  ]);
  const stats = viewer ? await loadReadingStats(supabase, viewer.id, timeZone) : null;
  const reading = shelf.filter((e) => e.status === "reading");
  const firstName = profile?.display_name.split(" ")[0] ?? "reader";

  return (
    <>
      <PageHeader
        eyebrow="Home"
        title={`${greeting()}, ${firstName}`}
        description="Here's what your clubs are up to."
      />

      <div className="grid gap-6 lg:grid-cols-[2fr_1fr]">
        <Card>
          <CardHeader>
            <CardTitle>Your clubs</CardTitle>
            <ButtonLink href="/clubs/new" variant="secondary" size="sm">
              New club
            </ButtonLink>
          </CardHeader>
          <CardBody>
            {clubs.length === 0 ? (
              <EmptyState
                title="No clubs yet"
                action={
                  <ButtonLink href="/clubs/new" size="sm">
                    Start a club
                  </ButtonLink>
                }
              >
                Start one for your friends, or open an invite link someone sent you.
              </EmptyState>
            ) : (
              <ul className="flex flex-col divide-y divide-line">
                {clubs.map((club) => (
                  <li key={club.id}>
                    <Link
                      href={`/clubs/${club.id}`}
                      className="flex items-center justify-between gap-4 rounded-md py-3 hover:text-accent"
                    >
                      <span className="font-medium">{club.name}</span>
                      <span className="flex items-center gap-2 text-sm text-ink-muted">
                        {club.role !== "member" && <Badge tone="accent">{club.role}</Badge>}
                        {club.member_count} {club.member_count === 1 ? "member" : "members"}
                      </span>
                    </Link>
                  </li>
                ))}
              </ul>
            )}
          </CardBody>
        </Card>

        <div className="flex flex-col gap-6">
          {stats && (
            <Card>
              <CardHeader>
                <CardTitle>This week</CardTitle>
                <ButtonLink href="/stats" variant="ghost" size="sm">
                  Stats
                </ButtonLink>
              </CardHeader>
              <CardBody className="flex flex-col gap-4 pt-3">
                <p className="text-sm text-ink-muted">
                  {streakText(stats.streaks.current, stats.streaks.atRisk)}
                  {stats.thisWeek.activeDays > 0 && ` ${describeAmount(stats.thisWeek)} so far.`}
                </p>
                <WeekBars days={stats.lastSevenDays} today={stats.today} />
                <div className="border-t border-line pt-4">
                  <ReadingGoal year={stats.year.year} pace={stats.goal} compact />
                </div>
              </CardBody>
            </Card>
          )}

          <Card>
            <CardHeader>
              <CardTitle>Currently reading</CardTitle>
              <ButtonLink href="/books/add" variant="ghost" size="sm">
                Add
              </ButtonLink>
            </CardHeader>
            <CardBody className="pt-2">
              {reading.length === 0 ? (
                <EmptyState
                  title="Nothing on the go"
                  action={
                    <ButtonLink href="/books/add" size="sm">
                      Add a book
                    </ButtonLink>
                  }
                >
                  Log pages, percent or audiobook time, whatever you&apos;re reading on.
                </EmptyState>
              ) : (
                <ul className="flex flex-col divide-y divide-line">
                  {reading.map((entry) => (
                    <li key={entry.id}>
                      <ShelfItem entry={entry} />
                    </li>
                  ))}
                </ul>
              )}
            </CardBody>
          </Card>
        </div>
      </div>
    </>
  );
}
