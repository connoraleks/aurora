import type { Metadata } from "next";
import Link from "next/link";
import { ButtonLink } from "@/components/ui/button";
import { Card, CardBody, CardHeader, CardTitle } from "@/components/ui/card";
import { EmptyState } from "@/components/ui/empty-state";
import { PageHeader } from "@/components/ui/page-header";
import { ActivityHeatmap, MonthBars, StatTile, WeekBars, streakText } from "@/components/stats";
import { NumbersTeaserRows } from "@/components/book-numbers";
import { DailyRings } from "@/components/daily-rings";
import { QuickestReads, YourSpeed } from "@/components/finish-times";
import { SharePictureButton } from "@/components/share-picture";
import { MonthWrapPicker } from "@/components/month-wrap-picker";
import { StreakFixer } from "@/components/streak-fixer";
import { showsStreakFix } from "@/domain/streak-fix";
import { READING_PICTURES, readingPicturesFor } from "@/domain/reading-pictures";
import { shareCardFileName } from "@/domain/share-card-files";
import { describeAmount, formatCount, formatHours } from "@/domain/stats";
import { YEAR_COLOR, yearColorTitle, yearColorYears } from "@/domain/year-color";
import { loadBookNumbers } from "@/lib/book-numbers";
import { getMyQuickestReads, getMyReadingSpeeds } from "@/lib/finish-times";
import { loadMonthWraps } from "@/lib/share-cards";
import { loadReadingStats } from "@/lib/stats";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Stats" };

const FORMAT_LABELS = { physical: "Paper", ebook: "Ebook", audiobook: "Audiobook", unknown: "Unspecified" } as const;

export default async function StatsPage() {
  const viewer = await getViewer();
  if (!viewer) return null;
  const [supabase, timeZone] = await Promise.all([createClient(), getViewerTimeZone()]);
  // The months for the monthly wrap load beside the stats; without them the page still shows.
  // So do your books in numbers: its card is a way in, so it is left out if that read fails.
  const [stats, wraps, numbers, speeds, quickest] = await Promise.all([
    loadReadingStats(supabase, viewer.id, timeZone),
    loadMonthWraps(supabase, viewer.id, timeZone).catch(() => []),
    loadBookNumbers(supabase, viewer.id, viewer.id, null, timeZone).catch((error) => {
      console.warn("book numbers failed", error);
      return null;
    }),
    getMyReadingSpeeds(),
    getMyQuickestReads(),
  ]);
  const { year, streaks } = stats;

  if (!stats.hasActivity && stats.allTime.booksFinished === 0) {
    return (
      <>
        <PageHeader back={{ href: "/home", label: "Home" }} title="Your reading" />
        <EmptyState
          title="No reading logged yet"
          action={
            <div className="flex flex-wrap justify-center gap-2">
              <ButtonLink href="/shelf" size="sm">
                Go to your library
              </ButtonLink>
              <ButtonLink href="/goals" size="sm" variant="secondary">
                Set a goal
              </ButtonLink>
            </div>
          }
        >
          Every time you log a page, percent or audiobook time, it shows up here as streaks, a year heatmap and totals.
        </EmptyState>
      </>
    );
  }

  // The year so far, and in January last year too: that's when a year in books gets shared.
  const shareYears = [
    ...(stats.today.slice(5, 7) === "01" ? [year.year - 1] : []),
    ...(year.booksFinished > 0 ? [year.year] : []),
  ];

  const colorYears = yearColorYears(stats);
  const pictures = readingPicturesFor({ today: stats.lastSevenDays.at(-1), finished: stats.allTime.booksFinished });

  const formats = Object.entries(year.finishedByFormat).filter(([, n]) => n > 0) as [
    keyof typeof FORMAT_LABELS,
    number,
  ][];

  return (
    <>
      <PageHeader back={{ href: "/home", label: "Home" }} title="Your reading" description={streakText(streaks.current, streaks.atRisk, stats.lastSevenDays)} />

      <div className="flex flex-col gap-6">
        <Card>
          <CardHeader>
            <CardTitle>Daily rings</CardTitle>
            <Link href="/goals" className="tap-target text-sm text-ink-muted hover:text-ink">
              Goals →
            </Link>
          </CardHeader>
          <CardBody>
            <DailyRings rings={stats.rings} />
          </CardBody>
        </Card>

        <section aria-label="Highlights" className="grid grid-cols-2 gap-3 md:grid-cols-4">
          <StatTile
            label="Streak"
            value={`${streaks.current} ${streaks.current === 1 ? "day" : "days"}`}
            hint={`Longest: ${streaks.longest}`}
          />
          <StatTile
            label={`Finished in ${year.year}`}
            value={year.booksFinished}
            hint={
              [
                year.issuesFinished > 0 && `+ ${year.issuesFinished} comic ${year.issuesFinished === 1 ? "issue" : "issues"}`,
                year.didNotFinish > 0 && `${year.didNotFinish} set aside`,
              ]
                .filter(Boolean)
                .join(" · ") || undefined
            }
          />
          <StatTile
            label={`Pages in ${year.year}`}
            value={formatCount(year.pages)}
            hint={`${year.activeDays} reading ${year.activeDays === 1 ? "day" : "days"}`}
          />
          <StatTile label={`Listened in ${year.year}`} value={formatHours(year.seconds)} />
        </section>

        {showsStreakFix(stats.streakFix, stats.hasActivity) && (
          <Card>
            <CardHeader>
              <CardTitle>Missed a day?</CardTitle>
            </CardHeader>
            <CardBody>
              <StreakFixer fix={stats.streakFix} />
            </CardBody>
          </Card>
        )}

        {shareYears.length + colorYears.length + wraps.length + pictures.length + (streaks.current > 0 ? 1 : 0) > 0 && (
          <Card>
            <CardHeader>
              <CardTitle>Share as a picture</CardTitle>
              <span className="text-sm text-ink-muted">For your story or a group chat. It doesn&apos;t name you.</span>
            </CardHeader>
            <CardBody className="flex flex-wrap gap-3">
              {pictures.map((kind) => (
                <SharePictureButton
                  key={kind}
                  label={READING_PICTURES[kind].label}
                  note={READING_PICTURES[kind].note}
                  request={{
                    endpoint: "/api/v1/share-card",
                    payload: { kind, tz: timeZone },
                    linkPath: "/",
                    fileName: shareCardFileName(kind),
                    alt: READING_PICTURES[kind].alt,
                    cutOut: kind === "bookmark",
                  }}
                />
              ))}
              {streaks.current > 0 && (
                <SharePictureButton
                  label={`My ${streaks.current}-day streak`}
                  request={{
                    endpoint: "/api/v1/share-card",
                    payload: { kind: "streak", tz: timeZone },
                    linkPath: "/",
                    fileName: shareCardFileName("streak"),
                    alt: `A ${streaks.current}-day reading streak on a picture to share`,
                  }}
                />
              )}
              {shareYears.map((y) => (
                <SharePictureButton
                  key={y}
                  label={`My ${y} in books`}
                  request={{
                    endpoint: "/api/v1/share-card",
                    payload: { kind: "year", year: y },
                    linkPath: "/",
                    fileName: shareCardFileName("year", y),
                    alt: `The books you finished in ${y} on a picture to share`,
                  }}
                />
              ))}
              {colorYears.map((y) => (
                <SharePictureButton
                  key={`color-${y}`}
                  label={yearColorTitle(y)}
                  note={YEAR_COLOR.note}
                  request={{
                    endpoint: "/api/v1/share-card",
                    payload: { kind: "year_color", year: y, tz: timeZone },
                    linkPath: "/",
                    fileName: shareCardFileName("year_color", y),
                    alt: YEAR_COLOR.alt,
                  }}
                />
              ))}
              {wraps.length > 0 && <MonthWrapPicker months={wraps} today={stats.today} timeZone={timeZone} />}
            </CardBody>
          </Card>
        )}

        {numbers?.teaser && (
          <Card>
            <CardHeader>
              <CardTitle>Your books in numbers</CardTitle>
              <span className="text-sm text-ink-muted">By rating, genre, author, decade and length</span>
            </CardHeader>
            <CardBody>
              <NumbersTeaserRows teaser={numbers.teaser} href="/stats/numbers" whose={{ mine: true }} />
            </CardBody>
          </Card>
        )}

        <div className="grid grid-cols-1 gap-6 lg:grid-cols-2">
          <Card>
            <CardHeader>
              <CardTitle>This week</CardTitle>
              <span className="text-sm text-ink-muted">{describeAmount(stats.thisWeek)}</span>
            </CardHeader>
            <CardBody>
              <WeekBars days={stats.lastSevenDays} today={stats.today} dayHref={(date) => `/stats/history?day=${date}`} />
            </CardBody>
          </Card>

          <Card>
            <CardHeader>
              <CardTitle>Finished in {year.year}</CardTitle>
              {formats.length > 0 && (
                <span className="text-sm text-ink-muted">
                  {formats.map(([f, n]) => `${n} ${FORMAT_LABELS[f].toLowerCase()}`).join(" · ")}
                </span>
              )}
            </CardHeader>
            <CardBody>
              <MonthBars counts={year.finishedByMonth} currentMonth={Number(stats.today.slice(5, 7)) - 1} />
            </CardBody>
          </Card>
        </div>

        <div className="grid grid-cols-1 items-start gap-6 lg:grid-cols-2">
          <YourSpeed speeds={speeds} />
          <QuickestReads reads={quickest} />
        </div>

        <Card>
          <CardHeader>
            <CardTitle>Reading days</CardTitle>
            <Link href="/stats/history" className="tap-target text-sm text-ink-muted hover:text-ink">
              History →
            </Link>
          </CardHeader>
          <CardBody>
            <ActivityHeatmap weeks={stats.heatmap} />
          </CardBody>
        </Card>

        <p className="text-sm text-ink-faint">
          All time: {stats.allTime.booksFinished} {stats.allTime.booksFinished === 1 ? "book" : "books"}
          {stats.allTime.issuesFinished > 0 &&
            ` and ${stats.allTime.issuesFinished} comic ${stats.allTime.issuesFinished === 1 ? "issue" : "issues"}`}{" "}
          finished,{" "}
          {describeAmount(stats.allTime).toLowerCase()} logged across {stats.allTime.activeDays}{" "}
          {stats.allTime.activeDays === 1 ? "day" : "days"}. Pages and listening time count from what you log, so books
          without a page count or audiobook length only add to streaks.
        </p>
      </div>
    </>
  );
}
