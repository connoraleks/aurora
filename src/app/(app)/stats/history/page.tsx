import type { Metadata } from "next";
import Link from "next/link";
import { BookMenu } from "@/components/book-menu";
import { HistoryCalendar, type CalendarDay } from "@/components/history-calendar";
import { ReadingLogEntry, ReadingLogList } from "@/components/reading-log-row";
import { BookCover } from "@/components/ui/book-cover";
import { Card } from "@/components/ui/card";
import { PageHeader } from "@/components/ui/page-header";
import { addMonths, dayToShow, monthGrid, type HistoryDay } from "@/domain/history";
import { loadHistoryMonth } from "@/lib/history";
import { createClient, getViewer } from "@/lib/supabase/server";
import { getViewerTimeZone } from "@/lib/time-zone";

export const metadata: Metadata = { title: "Reading history" };

const utc = (date: string, opts: Intl.DateTimeFormatOptions) => new Date(`${date}T12:00:00Z`).toLocaleDateString("en-US", { timeZone: "UTC", ...opts });
/** "December 2026" */
const monthTitle = (month: string) => utc(`${month}-01`, { month: "long", year: "numeric" });
/** "Thursday, December 3", with the year when it isn't this one. */
const dayTitle = (date: string, today: string) =>
  utc(date, { weekday: "long", month: "long", day: "numeric", ...(date.slice(0, 4) === today.slice(0, 4) ? {} : { year: "numeric" }) });

/** A day of the month: its books, each with what it counted and the entries behind it. */
function DayPanel({ date, day, today, time }: { date: string; day: HistoryDay | undefined; today: string; time: Intl.DateTimeFormat }) {
  return (
    <section className="flex flex-col gap-4">
      <div className="flex flex-col gap-1">
        <h2 className="font-display text-2xl font-semibold tracking-tight text-balance text-ink">{dayTitle(date, today)}</h2>
        <p className="text-ink-muted">{day?.summary ?? (date === today ? "Nothing logged yet today" : "Nothing logged")}</p>
      </div>
      {day?.books.map((book) => (
        <Card key={book.userBookId} className="flex flex-col gap-3 p-card">
          <BookMenu bookId={book.bookId} title={book.title} compact>
            <Link href={`/books/${book.bookId}`} className="group flex items-center gap-4">
              <BookCover title={book.title} src={book.coverUrl} className="w-12" />
              <span className="flex min-w-0 flex-col gap-0.5">
                <span className="font-display text-lg leading-snug font-semibold text-ink group-hover:underline">{book.title}</span>
                {book.summary && <span className="text-sm text-ink-muted">{book.summary}</span>}
              </span>
            </Link>
          </BookMenu>
          <div className="border-t border-line pt-3">
            <ReadingLogList
              rows={book.entries.map((entry) => (
                <ReadingLogEntry key={entry.id} event={entry} previousPage={entry.previous_page} bookId={book.bookId} when={time.format(new Date(entry.created_at))} />
              ))}
            />
          </div>
        </Card>
      ))}
    </section>
  );
}

/**
 * Your reading, day by day: a month as a calendar shaded by how much you read, and the day
 * you pick underneath (beside it on a wide screen) with each book and its log entries.
 */
export default async function HistoryPage({ searchParams }: { searchParams: Promise<{ month?: string; day?: string }> }) {
  const viewer = await getViewer();
  if (!viewer) return null;
  const [supabase, timeZone, asked] = await Promise.all([createClient(), getViewerTimeZone(), searchParams]);
  const history = await loadHistoryMonth(supabase, viewer.id, timeZone, asked.month ?? asked.day);
  const { month, today } = history;
  const days = new Map(history.days.map((d) => [d.date, d]));
  const time = new Intl.DateTimeFormat("en-US", { hour: "numeric", minute: "2-digit", timeZone });

  const weeks = monthGrid(month).map((week) =>
    week.map((date): CalendarDay | null => {
      if (!date) return null;
      const day = days.get(date);
      const future = date > today;
      const label = utc(date, { weekday: "long", month: "long", day: "numeric" });
      return { date, level: day?.level ?? 0, fixed: day?.fixed ?? false, future, label: future ? label : `${label}: ${day?.summary ?? "Nothing logged"}` };
    }),
  );
  const panels = Object.fromEntries(
    weeks
      .flat()
      .filter((cell): cell is CalendarDay => cell != null && !cell.future)
      .map((cell) => [cell.date, <DayPanel key={cell.date} date={cell.date} day={days.get(cell.date)} today={today} time={time} />]),
  );
  const link = (to: string, way: string) => ({ href: `/stats/history?month=${to}`, label: `${way} month, ${monthTitle(to)}` });

  return (
    <>
      <PageHeader back={{ href: "/stats", label: "Your reading" }} title="Reading history" />
      <HistoryCalendar
        key={month}
        month={month}
        title={monthTitle(month)}
        weeks={weeks}
        today={today}
        startDay={dayToShow(history, asked.day)}
        previous={month > history.firstMonth ? link(addMonths(month, -1), "Previous") : null}
        next={month < today.slice(0, 7) ? link(addMonths(month, 1), "Next") : null}
        readingDays={history.readingDays}
        summary={history.summary}
        panels={panels}
      />
    </>
  );
}
