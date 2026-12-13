import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { NextReadCard } from "@/components/next-read";
import { ContinueReading } from "@/components/continue-reading";
import { NewForYou } from "@/components/new-for-you";
import { CoverBackdrop } from "@/components/cover-backdrop";
import { ReadingGoal } from "@/components/reading-goal";
import { ShelfItem } from "@/components/shelf-item";
import { WeekBars, describeAmount, streakText } from "@/components/stats";
import { RingStack } from "@/components/daily-rings";
import { Badge } from "@/components/ui/badge";
import { BookCover } from "@/components/ui/book-cover";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { describeGoalPace } from "@/domain/stats";
import { GettingStarted } from "@/components/getting-started";
import { ReadingNowStrip } from "@/components/reading-now";
import { CHEER_EMOJI } from "@/domain/social";
import { getCheersForMe, getMyClubs, getMyProfile, getMyShelf, getReadingNow } from "@/lib/data";
import { scheduleCoverRefresh } from "@/lib/covers";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

// Room for the cover check that runs after the page is sent (see scheduleCoverRefresh).
export const maxDuration = 60;

export const metadata: Metadata = { title: "Home" };

function partOfDay(timeZone: string, now = new Date()) {
  const h = Number(new Intl.DateTimeFormat("en-US", { timeZone, hour: "numeric", hourCycle: "h23" }).format(now));
  const weekday = new Intl.DateTimeFormat("en-US", { timeZone, weekday: "long" }).format(now);
  const part = h < 5 ? "night" : h < 12 ? "morning" : h < 18 ? "afternoon" : "evening";
  return { weekday, part, greeting: h < 5 ? "Up late" : `Good ${part}` };
}

function Chip({ children, href }: { children: React.ReactNode; href?: string }) {
  const cls = "glass inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-[13px] font-semibold text-ink";
  return href ? (
    <Link href={href} className={`${cls} hover:border-line-strong`}>
      {children}
    </Link>
  ) : (
    <span className={cls}>{children}</span>
  );
}

export default async function HomePage() {
  const [viewer, supabase, timeZone] = await Promise.all([getViewer(), createClient(), getViewerTimeZone()]);
  // Stats are the slowest part, so they load alongside everything else, not after it.
  const [profile, clubs, shelf, readingNow, cheers, stats, friendships] = await Promise.all([
    getMyProfile(),
    getMyClubs(),
    getMyShelf(),
    getReadingNow(),
    getCheersForMe(),
    viewer ? loadReadingStats(supabase, viewer.id, timeZone) : null,
    // For Getting started: a friend, or a request you've sent, counts (same as the iPhone).
    viewer
      ? supabase
          .from("friendships")
          .select("id", { count: "exact", head: true })
          .or(`requester_id.eq.${viewer.id},and(addressee_id.eq.${viewer.id},status.eq.accepted)`)
      : null,
  ]);
  await scheduleCoverRefresh(supabase, viewer?.id);
  const reading = shelf.filter((e) => e.status === "reading");
  const upNext = shelf.filter((e) => e.status === "want_to_read").slice(0, 6);
  const [current, ...otherReading] = reading;
  const firstName = profile?.display_name.split(" ")[0] ?? "reader";
  const when = partOfDay(timeZone);

  return (
    <div className="flex flex-col gap-10">
      {current && <CoverBackdrop book={current.book} shelf={[...otherReading, ...upNext].map((e) => e.book)} />}
      <header className="flex flex-col gap-4">
        <p className="text-xs font-semibold tracking-[0.2em] text-ink-faint uppercase">
          {when.weekday} {when.part}
        </p>
        <h1 className="font-display text-5xl font-semibold tracking-tight text-balance text-ink sm:text-6xl">
          {when.greeting}, <em className="font-normal">{firstName}.</em>
        </h1>
        {stats && (
          <div className="flex flex-wrap gap-2">
            <Chip href="/stats">
              <RingStack rings={stats.rings} size={20} stroke={3} />
              {stats.rings[0].caption} today
            </Chip>
            <Chip href="/stats">
              {stats.streaks.current > 0 ? `🔥 ${stats.streaks.current}-day streak` : "Start a streak today"}
            </Chip>
            {stats.goal && (
              <Chip href="/stats">
                {stats.goal.finished} of {stats.goal.target} books in {stats.year.year} ·{" "}
                {describeGoalPace(stats.goal).split(".")[0]}
              </Chip>
            )}
            {stats.thisWeek.activeDays > 0 && <Chip>{describeAmount(stats.thisWeek)} this week</Chip>}
          </div>
        )}
        {cheers.length > 0 && (
          <ul aria-label="Cheers for you" className="flex flex-col gap-1 text-sm text-ink-muted">
            {cheers.slice(0, 3).map((c) => (
              <li key={c.id}>
                <span aria-hidden>{CHEER_EMOJI[c.emoji]}</span>{" "}
                <Link href={`/people/${c.from!.username}`} className="font-semibold text-ink hover:text-accent">
                  {c.from!.display_name.split(" ")[0]}
                </Link>{" "}
                cheered{" "}
                {c.event?.book ? (
                  <>
                    your {c.event.percent >= 100 ? "finish of" : "progress in"}{" "}
                    <Link href={`/books/${c.event.book.id}`} className="font-medium text-ink hover:text-accent">
                      {c.event.book.title}
                    </Link>
                  </>
                ) : (
                  "your reading"
                )}
              </li>
            ))}
          </ul>
        )}
      </header>

      <NewForYou />

      <ReadingNowStrip rows={readingNow} />

      <GettingStarted hasBook={shelf.length > 0} hasClub={clubs.length > 0} hasFriend={(friendships?.count ?? 0) > 0} />

      {/* Two columns from 600px: the unfolded iPhone Duo is about 626px wide in a browser. */}
      <div className="grid gap-6 min-[600px]:grid-cols-2 lg:grid-cols-[1.5fr_1fr]">
        {current ? (
          <ContinueReading
            entry={current}
            othersReading={otherReading.length}
            estimate={stats?.estimates[current.id]}
            today={stats?.today}
          />
        ) : (
          <Suspense fallback={<Card className="min-h-48 animate-pulse" aria-busy="true" />}>
            <NextReadCard />
          </Suspense>
        )}

        {stats && (
          <Card>
            <CardHeader>
              <CardTitle>This week</CardTitle>
              <Link href="/stats" className="text-sm text-ink-muted hover:text-ink">
                Stats →
              </Link>
            </CardHeader>
            <CardBody className="flex flex-col gap-5 pt-4">
              <p className="text-sm text-ink-muted">{streakText(stats.streaks.current, stats.streaks.atRisk, stats.lastSevenDays)}</p>
              <WeekBars days={stats.lastSevenDays} today={stats.today} />
              <div className="border-t border-line pt-5">
                <ReadingGoal year={stats.year.year} pace={stats.goal} compact />
              </div>
            </CardBody>
          </Card>
        )}
      </div>

      <div className="grid gap-6 min-[600px]:grid-cols-2">
        <Card>
          <CardHeader>
            <CardTitle>Your clubs</CardTitle>
            <ButtonLink href="/clubs/new" variant="secondary" size="sm">
              New club
            </ButtonLink>
          </CardHeader>
          <CardBody className="pt-3">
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
                      className="flex items-center justify-between gap-4 py-3 hover:text-accent"
                    >
                      <span className="font-display text-lg font-semibold">{club.name}</span>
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

        <Card>
          <CardHeader>
            <CardTitle>Also reading</CardTitle>
            <ButtonLink href="/books/add" variant="ghost" size="sm">
              Add
            </ButtonLink>
          </CardHeader>
          <CardBody className="pt-2">
            {otherReading.length === 0 ? (
              <p className="py-3 text-sm text-ink-muted">
                Just the one for now. Add another if you read more than one book at a time.
              </p>
            ) : (
              <ul className="flex flex-col divide-y divide-line">
                {otherReading.map((entry) => (
                  <li key={entry.id}>
                    <ShelfItem entry={entry} estimate={stats?.estimates[entry.id]} today={stats?.today} />
                  </li>
                ))}
              </ul>
            )}
          </CardBody>
        </Card>
      </div>

      {upNext.length > 0 && (
        <section aria-labelledby="up-next" className="flex flex-col gap-4">
          <div className="flex items-baseline justify-between">
            <h2 id="up-next" className="font-display text-xl font-semibold">
              Up next
            </h2>
            <Link href="/shelf" className="text-sm text-ink-muted hover:text-ink">
              Library →
            </Link>
          </div>
          <ul className="grid grid-cols-3 gap-4 sm:grid-cols-6">
            {upNext.map((e) => (
              <li key={e.id}>
                <Link href={`/books/${e.book.id}`} className="group flex flex-col gap-2">
                  <BookCover
                    title={e.book.title}
                    authors={e.book.authors}
                    src={e.book.cover_url}
                    className="w-full transition-transform group-hover:-translate-y-1"
                  />
                  <span className="truncate text-sm text-ink-muted group-hover:text-ink">{e.book.title}</span>
                </Link>
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  );
}
