package live.bookworms.app.stats

import live.bookworms.app.data.ReadingStats
import live.bookworms.rules.DayActivity
import live.bookworms.rules.Days
import live.bookworms.rules.FixDay
import live.bookworms.rules.FixState
import live.bookworms.rules.FixWeek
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
