package live.bookworms.rules

import java.math.BigDecimal
import java.math.RoundingMode
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.serialization.Serializable

/** What a day's log counted (src/domain/stats.ts). */
@Serializable
data class DayActivity(
    /** YYYY-MM-DD in the reader's time zone. */
    val date: String,
    val pages: Int = 0,
    val seconds: Int = 0,
    /** Listening as pages: the share of the audiobook heard times the book's pages. */
    val listenedPages: Int = 0,
    val percent: Double = 0.0,
    /** Time read and listened. */
    val minutes: Int? = null,
) {
    /** One number for a day's bar and shade: pages read and heard, else percent points. */
    val effort: Double get() = (pages + listenedPages).toDouble().takeIf { it > 0 } ?: percent

    /** A timed sitting that didn't move the place counts too. */
    val wasRead: Boolean get() = effort > 0 || (minutes ?: 0) > 0

    /** What its bar says: "412", "1.2k", "45m" or "5%". */
    val short: String
        get() = when {
            // Rounded as JavaScript does it, from what the number really is.
            pages >= 1000 -> "${BigDecimal(pages / 1000.0).setScale(1, RoundingMode.HALF_UP).toPlainString().removeSuffix(".0")}k"
            pages > 0 -> "$pages"
            seconds > 0 -> ReadingDays.hours(seconds)
            percent > 0 -> "${Percent.amount(percent).coerceAtLeast(1)}%"
            wasRead -> ReadingDays.hours((minutes ?: 0) * 60)
            else -> ""
        }
}

object ReadingDays {
    /** "40 pages · 1h 5m listened" */
    fun amount(pages: Int, seconds: Int): String =
        listOfNotNull(Words.counted(pages, "page").takeIf { pages > 0 }, "${hours(seconds)} listened".takeIf { seconds > 0 }).joinToString(" · ").ifEmpty { "Nothing logged" }

    /** "12h", "3h 20m" or "45m". */
    fun hours(seconds: Int): String {
        val minutes = Math.round(seconds / 60.0).toInt()
        val hours = minutes / 60
        return when {
            minutes < 60 -> "${minutes}m"
            hours >= 10 || minutes % 60 == 0 -> "${hours}h"
            else -> "${hours}h ${minutes % 60}m"
        }
    }

    /** "5-day streak. Nice." Without one it says when in the last [week] you read. */
    fun streak(current: Int, atRisk: Boolean, week: List<DayActivity>): String {
        if (current > 0) return "$current-day streak. ${if (atRisk) "Read today to keep it going." else "Nice."}"
        val last = week.lastOrNull { it.wasRead } ?: return "Log some reading today to start a streak."
        return "Last read ${Days.text(last.date, "EEEE")}. Read today to start a new streak."
    }

    /** What the year of squares says aloud. */
    fun daysRead(count: Int): String = "${Words.counted(count, "day")} with reading"

    /** What the year's bars say aloud: "January 2, March 1". [through] is this month, counted from 0. */
    fun months(finished: List<Int>, through: Int): String =
        finished.take(through + 1).mapIndexedNotNull { i, books -> if (books > 0) "${Month.of(i + 1).getDisplayName(TextStyle.FULL, Locale.US)} $books" else null }
            .joinToString().ifEmpty { "None yet this year" }
}
