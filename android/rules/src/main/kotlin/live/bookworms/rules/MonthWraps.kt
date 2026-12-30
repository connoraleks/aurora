package live.bookworms.rules

import java.time.YearMonth
import kotlinx.serialization.Serializable

/** One number a month has, and what it would say: "4 books finished". */
@Serializable
data class WrapLine(val stat: String, val text: String)

/** A [month] (YYYY-MM) you can make a picture of. */
@Serializable
data class WrapMonth(val month: String, val title: String, val stats: List<WrapLine> = emptyList(), val hasCovers: Boolean = false) {
    val available: List<String> get() = stats.map { it.stat }
}

/** A month of reading as a picture, with the numbers you pick (src/domain/month-wrap.ts). The website works them out. */
object MonthWraps {
    const val TITLE = "My month in books"

    /** What finished books count under. */
    const val BOOKS = "books"

    /** So many numbers fit on a picture. */
    const val MOST = 4

    /** So long into a month the one before is what you'd share. */
    private const val FIRST_WEEK = 7

    /** In the order they're offered and drawn. */
    private val ALL = listOf(BOOKS, "pages", "hours", "days", "streak", "best_day", "top_rated")

    /** Without the numbers this version of the app doesn't know. */
    fun known(months: List<WrapMonth>): List<WrapMonth> = months.map { month -> month.copy(stats = month.stats.filter { it.stat in ALL }) }

    /** The month to open on. [months] is newest first. */
    fun first(months: List<String>, today: String): String? {
        val last = YearMonth.parse(today.take(7)).minusMonths(1).toString()
        return if (today.takeLast(2).toInt() <= FIRST_WEEK && last in months) last else months.firstOrNull()
    }

    fun picks(available: List<String>): List<String> = available.take(MOST)

    /** A full picture takes no more, and the last number stays. */
    fun canToggle(picked: List<String>, stat: String): Boolean = if (stat in picked) picked.size > 1 else picked.size < MOST

    fun toggle(picked: List<String>, stat: String): List<String> = when {
        !canToggle(picked, stat) -> picked
        stat in picked -> picked - stat
        else -> ALL.filter { it == stat || it in picked }
    }
}
