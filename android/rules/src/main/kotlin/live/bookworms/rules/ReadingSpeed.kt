package live.bookworms.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One of your books as my_reading_speeds has it, by eye or by ear. */
@Serializable
data class BookSpeed(
    @SerialName("book_id") val bookId: String,
    val title: String,
    @SerialName("cover_url") val coverUrl: String? = null,
    val listening: Boolean,
    val pages: Double,
    val seconds: Double,
    /** How fast the audiobook played, where that's known. */
    val speed: Double? = null,
    /** Worked out from a screenshot's speed, not measured. */
    val estimated: Boolean,
)

/** A row of my_quickest_reads. */
@Serializable
data class QuickRead(
    @SerialName("book_id") val bookId: String,
    val title: String,
    @SerialName("cover_url") val coverUrl: String? = null,
    val pages: Int,
    val days: Int,
)

/** What your reading speed is called (src/domain/finish-times.ts). Whose it is and what was measured, the database decides. */
object ReadingSpeed {
    const val NOTHING_YET = "Read or listen in the app, use the reading timer, or log from an Audible screenshot that shows its speed. Your pages an hour show up here."
    const val QUICKEST = "Ranked by pages a day, so long and short books compare fairly."

    /** How many books each list on Stats shows. */
    const val BOOKS = 5

    /** Your speed over all your books. */
    data class Overall(val reading: BookSpeed?, val listening: BookSpeed?)

    /** Pages an hour, whole. */
    fun pagesAnHour(s: BookSpeed): Int = if (s.seconds > 0) Math.round(s.pages / (s.seconds / 3600)).toInt() else 0

    /** "2×", "1.25×": to the nearest 0.05, the steps players offer. */
    fun times(speed: Double): String {
        val hundredths = Math.round(speed * 20) * 5
        val decimals = (hundredths % 100).toString().padStart(2, '0').trimEnd('0')
        return "${hundredths / 100}${if (decimals.isEmpty()) "" else ".$decimals"}×"
    }

    /** "about 62" for an estimate, else "43". */
    fun value(s: BookSpeed): String = (if (s.estimated) "about " else "") + Words.formatCount(pagesAnHour(s))

    /** "357 pages in 7h 0m", or where an estimate comes from. */
    fun detail(s: BookSpeed): String {
        if (s.estimated) return "Estimate, from ${times(s.speed ?: 1.0)} in your last screenshot"
        val at = s.speed?.takeIf { s.listening }?.let { ", at ${times(it)}" }.orEmpty()
        return "${Words.counted(Math.round(s.pages).toInt().coerceAtLeast(1), "page")} in ${Durations.words(s.seconds.toInt())}$at"
    }

    /** What the number counts: "pages an hour, reading", or "pages an hour, listening at 2×". */
    fun label(listening: Boolean, speed: Double?): String =
        if (listening) "pages an hour, listening${speed?.let { " at ${times(it)}" }.orEmpty()}" else "pages an hour, reading"

    /** By eye and by ear. By ear, measured time wins; with none, it's the estimate from your latest screenshot (rows come latest first). */
    fun overall(rows: List<BookSpeed>): Overall {
        val (heard, read) = rows.partition { it.listening }
        return Overall(sum(read), sum(heard.filterNot { it.estimated }) ?: heard.firstOrNull())
    }

    private fun sum(rows: List<BookSpeed>): BookSpeed? {
        val timed = rows.filter { it.speed != null }
        val seconds = timed.sumOf { it.seconds }
        return rows.firstOrNull()?.copy(
            pages = rows.sumOf { it.pages },
            seconds = rows.sumOf { it.seconds },
            speed = if (seconds > 0) timed.sumOf { it.speed!! * it.seconds } / seconds else null,
        )
    }

    /** "89 a day". */
    fun aDay(read: QuickRead): String = "${Words.formatCount(Math.round(read.pages / read.days.coerceAtLeast(1).toDouble()).toInt().coerceAtLeast(1))} a day"

    /** "357 pages in 4 days". */
    fun quick(read: QuickRead): String = "${Words.counted(read.pages, "page")} in ${Words.counted(read.days, "day")}"

    /** "Day 5, on course for 9 days" while you read it. [finishOn] is the day you'd finish at your pace. */
    fun courseLine(startedOn: String?, finishOn: String?, today: String): String? {
        val day = Days.daysBetween(startedOn ?: return null, today) + 1
        // Months in, the count stops being useful, and says so unkindly.
        if (day !in 1..90) return null
        val total = finishOn?.let { Days.daysBetween(startedOn, it) + 1 }
        return "Day $day" + if (total != null && total in day..365) ", on course for ${Words.counted(total, "day")}" else ""
    }
}
