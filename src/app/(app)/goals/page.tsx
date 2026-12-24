import type { Metadata } from "next";
import Link from "next/link";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { ButtonLink } from "@/components/ui/button";
import { PageHeader } from "@/components/ui/page-header";
import { ClubGoalSummary } from "@/components/club-goal";
import { DailyGoal } from "@/components/daily-goal";
import { FinishBooks } from "@/components/finish-by";
import { ShelfGoals } from "@/components/shelf-goals";
import { ReadMore } from "@/components/pace-goal";
import { ReadingGoal } from "@/components/reading-goal";
import { clubGoalPath } from "@/domain/club-goals";
import { getClubGoals } from "@/lib/club-goals";
import { getMyCollections, getMyProfile, getMyShelf } from "@/lib/data";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Goals" };

/**
 * Everything you're aiming for, in one place: the year, every day, books to finish by a date,
 * books to read, reading a little more, and your clubs. The one page where goals are set; Home and your profile show
 * them and lead here. The iPhone app has the same
 * page (ios/Aurora/Goals/GoalsView.swift). A club's own goal page is /clubs/[id]/goal.
 */
export default async function GoalsPage() {
  const viewer = await getViewer();
  if (!viewer) return null;
  const [supabase, timeZone] = await Promise.all([createClient(), getViewerTimeZone()]);
  const [profile, stats, clubs, shelf, shelves] = await Promise.all([
    getMyProfile(),
    loadReadingStats(supabase, viewer.id, timeZone),
    getClubGoals(),
    getMyShelf(),
    getMyCollections(),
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

        <Card id="finish" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>Finish by</CardTitle>
          </CardHeader>
          <CardBody>
            <FinishBooks
              goals={stats.finishGoals}
              // Reading now first: most dates are for a book already started.
              books={shelf
                .filter((e) => e.status === "reading" || e.status === "want_to_read")
                .sort((a, b) => Number(b.status === "reading") - Number(a.status === "reading"))
                .map((e) => ({
                  userBookId: e.id,
                  bookId: e.book_id,
                  title: e.book.title,
                  authors: e.book.authors,
                  cover: e.book.cover_url,
                  copy: { percent: e.progress_percent, format: e.format, pages: e.total_pages ?? e.book.page_count, seconds: e.total_seconds },
                }))}
              today={stats.today}
              average={stats.dailyAverage}
            />
          </CardBody>
        </Card>

        <Card id="books" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>Books to read</CardTitle>
          </CardHeader>
          <CardBody>
            <ShelfGoals
              goals={stats.shelfGoals}
              shelves={shelves}
              books={shelf.map((e) => ({
                id: e.id,
                bookId: e.book_id,
                title: e.book.title,
                authors: e.book.authors,
                cover: e.book.cover_url,
                status: e.status,
              }))}
              today={stats.today}
            />
          </CardBody>
        </Card>

        <Card id="more" className="scroll-mt-24">
          <CardHeader>
            <CardTitle>Read a little more</CardTitle>
          </CardHeader>
          <CardBody>
            <ReadMore goal={stats.paceGoal} weeks={stats.weekAverages} average={stats.dailyAverage} unit={stats.dailyGoalUnit} today={stats.today} />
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
