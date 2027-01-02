package live.bookworms.app.data

import kotlinx.serialization.Serializable
import live.bookworms.rules.DailyAverage
import live.bookworms.rules.DayActivity
import live.bookworms.rules.FinishEstimate
import live.bookworms.rules.FinishGoal
import live.bookworms.rules.FixWeek
import live.bookworms.rules.GoalPace
import live.bookworms.rules.PaceGoal
import live.bookworms.rules.ShelfGoal
import live.bookworms.rules.UpcomingGoal
import live.bookworms.rules.WeekAverage

/**
 * What the website works out from your log. [today] is your own day; [estimates] go by copy. A phone
 * can still have what an older version kept, so everything since has a default.
 */
@Serializable
data class ReadingStats(
    val today: String,
    val estimates: Map<String, FinishEstimate> = emptyMap(),
    val streaks: Streaks = Streaks(),
    val thisWeek: Totals = Totals(),
    /** Oldest first, up to today. */
    val lastSevenDays: List<DayActivity> = emptyList(),
    val year: Year = Year(),
    /** A year of weeks, Monday first. */
    val heatmap: List<List<Cell>> = emptyList(),
    val allTime: AllTime = AllTime(),
    /** Whether you ever logged anything. */
    val hasActivity: Boolean = false,
    /** The year's goal when it counts books. */
    val goal: GoalPace? = null,
    /** The year's goal, whatever it counts. */
    val yearGoal: GoalPace? = null,
    val rings: List<Ring> = emptyList(),
    val streakFix: FixWeek? = null,
    /** Next year with its goal so far, all through December. */
    val upcomingGoal: UpcomingGoal? = null,
    /** The year Home asks for a goal for: all through December and January, until it has one or you closed that. */
    val goalPrompt: Int? = null,
    /** Your books with a day to finish them by, soonest first. */
    val finishGoals: List<FinishGoal> = emptyList(),
    val shelfGoals: List<ShelfGoal> = emptyList(),
    val paceGoal: PaceGoal? = null,
    /** The last four weeks, oldest first. The last one is the seven days up to today. */
    val weekAverages: List<WeekAverage> = emptyList(),
    val dailyAverage: DailyAverage = DailyAverage(),
    val dailyGoal: Int = 20,
    val dailyGoalUnit: String = "pages",
    val dailyGoalMinutes: Int = 30,
    val weekDaysGoal: Int = 5,
) {
    /** More than when you'll finish, which is all an older version kept. */
    val known: Boolean get() = lastSevenDays.isNotEmpty()

    val currentGoal: GoalPace? get() = yearGoal ?: goal

    /** What closes the day's ring and the week's. */
    val daily: DailyGoal get() = DailyGoal(dailyGoal, dailyGoalUnit, dailyGoalMinutes, weekDaysGoal)

    @Serializable
    data class Streaks(val current: Int = 0, val longest: Int = 0, /** It ends unless you read today. */ val atRisk: Boolean = false)

    @Serializable
    data class Totals(val pages: Int = 0, val seconds: Int = 0)

    /** [issuesFinished] are single comics, counted apart from books. */
    @Serializable
    data class Year(
        val year: Int = 0, val booksFinished: Int = 0, val issuesFinished: Int = 0, val finishedPages: Int = 0, val finishedSeconds: Int = 0,
        val activeDays: Int = 0, /** From January. */ val finishedByMonth: List<Int> = emptyList(),
    )

    /** A day of the year of squares: how dark it is, from 0 to 4, and what was read. */
    @Serializable
    data class Cell(val date: String, val level: Int, val day: DayActivity? = null, val future: Boolean = false)

    @Serializable
    data class AllTime(val pages: Int = 0, val seconds: Int = 0, val activeDays: Int = 0, val booksFinished: Int = 0, val issuesFinished: Int = 0)

    /** "today", "week" or "streak", and how far round it is. [unit] is what today's counts. */
    @Serializable
    data class Ring(val key: String, val label: String, val fraction: Double, val closed: Boolean, val caption: String, val value: Int = 0, val target: Int = 0, val unit: String = "pages")
}

/** A month of your log, day by day, with its words (src/domain/history.ts). */
@Serializable
data class ReadingHistory(
    /** YYYY-MM */
    val month: String,
    val today: String,
    /** The month of your first entry. */
    val firstMonth: String,
    /** "18 reading days" */
    val readingDays: String,
    /** "412 pages · 6h 20m listened", or empty. */
    val summary: String,
    /** Those with an entry or a fix, oldest first. */
    val days: List<Day>,
) {
    /** [level] is its shade, as in the year of squares. A [fixed] one was marked as read afterwards. */
    @Serializable
    data class Day(val date: String, val level: Int, val fixed: Boolean, val summary: String, val books: List<Book> = emptyList())

    /** [entries] have the newest first. [summary] is empty when they counted nothing new. */
    @Serializable
    data class Book(val userBookId: String, val bookId: String, val title: String, val coverUrl: String? = null, val summary: String, val entries: List<LogEvent>)

    fun day(date: String): Day? = days.find { it.date == date }

    /** What shows once an entry is deleted, until the website has worked out what the others count now. */
    fun without(entryId: Long): ReadingHistory = copy(
        days = days.map { day ->
            day.copy(books = day.books.mapNotNull { book -> book.copy(entries = book.entries.filter { it.id != entryId }).takeIf { it.entries.isNotEmpty() } })
        },
    )
}
