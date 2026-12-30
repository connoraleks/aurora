package live.bookworms.app.stats

import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.ReadingHistory
import live.bookworms.app.data.ReadingStats
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.DayActivity
import live.bookworms.rules.Days
import live.bookworms.rules.FixDay
import live.bookworms.rules.FixState
import live.bookworms.rules.FixWeek
import live.bookworms.rules.GoalPace
import live.bookworms.rules.QuickRead

/** A Tuesday at the end of a year with some reading in it. */
internal val someStats = ReadingStats(
    today = "2026-12-29",
    streaks = ReadingStats.Streaks(current = 5, longest = 21),
    thisWeek = ReadingStats.Totals(pages = 55, seconds = 3_900),
    lastSevenDays = listOf(
        DayActivity("2026-12-23", pages = 40), DayActivity("2026-12-24"), DayActivity("2026-12-25", pages = 1), DayActivity("2026-12-26", seconds = 3_600, listenedPages = 30),
        DayActivity("2026-12-27", pages = 188), DayActivity("2026-12-28", pages = 20), DayActivity("2026-12-29", pages = 35, seconds = 3_900, listenedPages = 32),
    ),
    year = ReadingStats.Year(2026, booksFinished = 23, issuesFinished = 5, finishedPages = 7_420, finishedSeconds = 90_000, activeDays = 212, finishedByMonth = listOf(2, 1, 3, 0, 2, 4, 1, 2, 2, 3, 2, 1)),
    allTime = ReadingStats.AllTime(pages = 19_004, seconds = 270_000, activeDays = 611, booksFinished = 71, issuesFinished = 5),
    hasActivity = true,
    heatmap = List(53) { week ->
        List(7) { day ->
            val date = Days.addDays("2025-12-29", week * 7 + day)
            val level = (week * 5 + day * 3) % 7 - 2
            ReadingStats.Cell(date, level.coerceAtLeast(0), if (level > 0) DayActivity(date, pages = level * 20) else null, future = date > "2026-12-29")
        }
    },
    rings = listOf(
        ReadingStats.Ring("today", "Today", 1.0, true, "67 of 30 pages"), ReadingStats.Ring("week", "This week", 0.8, false, "4 of 5 days"), ReadingStats.Ring("streak", "Streak", 5 / 7.0, false, "5 of 7 days"),
    ),
    streakFix = FixWeek(
        listOf(
            FixDay("2026-12-22", FixState.Read), FixDay("2026-12-23", FixState.Read), FixDay("2026-12-24", FixState.Missed), FixDay("2026-12-25", FixState.Read),
            FixDay("2026-12-26", FixState.Fixed), FixDay("2026-12-27", FixState.Read), FixDay("2026-12-28", FixState.Read),
        ),
        left = 3,
    ),
    yearGoal = GoalPace(target = 24, finished = 23, percent = 95, delta = -1, status = "behind", perMonthNeeded = 1.0, daysLeft = 2),
)

/** An entry in your history: the page you were on at an hour of a day. */
internal fun entry(id: Long, day: String, page: Int, before: Int? = null, hour: Int = 20, note: String? = null) =
    LogEvent(id, "physical", percent = page / 4.0, page = page, pageBefore = before, note = note, createdAt = "${day}T${"%02d".format(hour)}:05:00Z")

/** What was read of a book on a day. */
internal fun read(title: String, summary: String, vararg entries: LogEvent) = ReadingHistory.Book("id-$title", "book-$title", title, summary = summary, entries = entries.toList())

/** The last three months of [someStats]' year, the first of them the first ever. */
internal val someMonths = listOf(
    ReadingHistory(
        "2026-12", "2026-12-29", "2026-10", "4 reading days", "283 pages · 1h 5m listened",
        listOf(
            ReadingHistory.Day("2026-12-03", 1, false, "20 pages", listOf(read("Emma", "20 pages", entry(31, "2026-12-03", 60, 40)))),
            ReadingHistory.Day("2026-12-26", 0, true, "Marked as read to keep your streak"),
            ReadingHistory.Day(
                "2026-12-28", 4, false, "228 pages",
                listOf(
                    read("Piranesi", "188 pages", entry(36, "2026-12-28", 248, 200, 21), entry(35, "2026-12-28", 200, 160, 18), entry(34, "2026-12-28", 160, 100, 12), entry(33, "2026-12-28", 100, 60, 9, "The statues!")),
                    read("Emma", "40 pages", entry(32, "2026-12-28", 100, 60, 8)),
                ),
            ),
            ReadingHistory.Day("2026-12-29", 2, false, "35 pages", listOf(read("Piranesi", "35 pages", entry(37, "2026-12-29", 283, 248)))),
        ),
    ),
    ReadingHistory("2026-11", "2026-12-29", "2026-10", "1 reading day", "40 pages", listOf(ReadingHistory.Day("2026-11-20", 2, false, "40 pages", listOf(read("Emma", "40 pages", entry(21, "2026-11-20", 40)))))),
    ReadingHistory("2026-10", "2026-12-29", "2026-10", "1 reading day", "12 pages", listOf(ReadingHistory.Day("2026-10-05", 1, false, "12 pages", listOf(read("Fog", "12 pages", entry(11, "2026-10-05", 12)))))),
).associateBy { it.month }

/** Read and heard, the latest first. */
internal val someSpeeds = listOf(
    BookSpeed("book-1", "The Lantern Keeper", null, listening = true, pages = 124.0, seconds = 7200.0, speed = 2.0, estimated = false),
    BookSpeed("book-1", "The Lantern Keeper", null, listening = false, pages = 357.0, seconds = 29_880.0, estimated = false),
    BookSpeed("book-2", "Salt Road", null, listening = false, pages = 60.0, seconds = 7200.0, estimated = false),
)

internal val someQuickest = listOf(QuickRead("book-2", "Salt Road", null, pages = 357, days = 4), QuickRead("book-1", "The Lantern Keeper", null, pages = 40, days = 1))
