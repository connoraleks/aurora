package live.bookworms.app.stats

import live.bookworms.app.data.ReadingStats
import live.bookworms.rules.DayActivity
import live.bookworms.rules.GoalPace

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
    yearGoal = GoalPace(target = 24, finished = 23, percent = 95, delta = -1, status = "behind", perMonthNeeded = 1.0, daysLeft = 2),
)
