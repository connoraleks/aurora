package live.bookworms.rules

import kotlin.math.abs
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One week of a book read together: what to read, and how far that is in the book. */
@Serializable
data class BuddyWeek(val label: String, @SerialName("to_percent") val toPercent: Double, @SerialName("starts_on") val starts: String, @SerialName("ends_on") val ends: String)

/** A chapter and where it ends, as a percent of the book. */
@Serializable
data class ScheduleChapter(val title: String, val endPercent: Double)

/** How a reader stands against a week. */
enum class WeekStanding { Done, Now, Behind, Later }

/** A buddy read's days and weeks (buddy-schedule.ts): by chapter when the book has enough of them, else by page, else by percent. */
object BuddySchedule {
    const val MOST_WEEKS = 52
    const val LONGEST_LABEL = 80

    /** The last day can be so many days after the first. */
    const val LONGEST_DAYS = 366

    /** A week for every seven days that begin. None when the days go backwards. */
    fun count(starts: String, ends: String): Int {
        val days = Days.daysBetween(starts, ends) + 1
        return if (days < 1) 0 else ((days + 6) / 7).coerceAtMost(MOST_WEEKS)
    }

    /** "Chapter 4", "Chapters 1–6", or "Prologue – Chapter 3" when one of them has no number. */
    fun range(first: String, last: String): String {
        val (from, to) = Chapters.key(first) to Chapters.key(last)
        return when {
            !from.startsWith(NUMBERED) || !to.startsWith(NUMBERED) -> short(if (first == last) first.trim() else "${first.trim()} – ${last.trim()}")
            from == to -> "Chapter ${from.removePrefix(NUMBERED)}"
            else -> "Chapters ${from.removePrefix(NUMBERED)}–${to.removePrefix(NUMBERED)}"
        }
    }

    private const val NUMBERED = "ch:"

    /** As the database counts letters, so nothing is cut through its middle. */
    private fun short(label: String): String =
        if (Words.length(label) <= LONGEST_LABEL) label else label.take(label.offsetByCodePoints(0, LONGEST_LABEL - 1)).trimEnd() + "…"

    /** For each week the last chapter it covers, as even as the chapters allow. */
    private fun lastChapters(chapters: List<ScheduleChapter>, weeks: Int): List<Int> {
        var before = -1
        return List(weeks) { week ->
            val even = (week + 1).toDouble() / weeks * 100
            // Every week still to come gets a chapter of its own.
            val latest = chapters.size - (weeks - week)
            val last = if (week == weeks - 1) chapters.lastIndex else (before + 1..latest).minBy { abs(chapters[it].endPercent - even) }
            last.also { before = it }
        }
    }

    private fun hundredths(percent: Double) = Math.round(percent * 100) / 100.0

    fun split(starts: String, ends: String, chapters: List<ScheduleChapter> = emptyList(), pages: Int? = null): List<BuddyWeek> {
        val count = count(starts, ends)
        val lasts = if (count > 0 && chapters.size >= count) lastChapters(chapters, count) else null
        val length = pages?.takeIf { it > 0 && it >= count }
        var page = 1
        return List(count) { week ->
            val end = week == count - 1
            val even = if (end) 100.0 else hundredths((week + 1).toDouble() / count * 100)
            val (label, percent) = when {
                lasts != null -> {
                    val from = chapters[if (week == 0) 0 else lasts[week - 1] + 1]
                    val to = chapters[lasts[week]]
                    range(from.title, to.title) to if (end) 100.0 else hundredths(to.endPercent.coerceIn(0.0, 100.0))
                }
                length != null -> {
                    val from = page
                    val to = if (end) length else Math.round(even / 100 * length).toInt().coerceAtLeast(from)
                    page = to + 1
                    (if (from == to) "Page $to" else "Pages $from–$to") to even
                }
                else -> (if (end) "To the end" else "To ${Percent.text(even)}") to even
            }
            BuddyWeek(label, percent, Days.addDays(starts, week * 7), if (end) ends else Days.addDays(starts, week * 7 + 6))
        }
    }

    /** Which week is on. None before the first and after the last. */
    fun now(weeks: List<BuddyWeek>, today: String): Int? = weeks.indexOfFirst { today in it.starts..it.ends }.takeIf { it >= 0 }

    /** "Jan 5 – Feb 1", "From Jan 5" or "Finish by Feb 1". */
    fun dates(starts: String?, ends: String?): String? = when {
        starts != null && ends != null -> "${Days.shortDay(starts)} – ${Days.shortDay(ends)}"
        starts != null -> "From ${Days.shortDay(starts)}"
        ends != null -> "Finish by ${Days.shortDay(ends)}"
        else -> null
    }

    fun standing(week: BuddyWeek, mine: Double?, today: String): WeekStanding = when {
        mine != null && mine >= week.toPercent -> WeekStanding.Done
        today > week.ends -> WeekStanding.Behind
        today >= week.starts -> WeekStanding.Now
        else -> WeekStanding.Later
    }
}
