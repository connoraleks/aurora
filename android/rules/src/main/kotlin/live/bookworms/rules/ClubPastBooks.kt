package live.bookworms.rules

import java.time.Month
import java.time.format.TextStyle
import java.util.Locale
import kotlinx.serialization.Serializable

/** The month and year a club read a book. Nobody has to remember either, and there's never a [month] without its [year]. */
@Serializable
data class ReadWhen(val year: Int? = null, val month: Int? = null) {
    /** "Mar 2024", or "2024" when that's all anyone remembers. Null when it's not known. A [long] one spells the month out. */
    fun text(long: Boolean = false): String? {
        if (year == null) return null
        val name = month?.takeIf { it in 1..12 }?.let(ClubPastBooks::monthName) ?: return "$year"
        return "${if (long) name else name.take(3)} $year"
    }

    /** With another [year], or none. A month of it that hasn't come goes. */
    fun inYear(year: Int?, today: String): ReadWhen = ReadWhen(year, month?.takeIf { year != null && it in ClubPastBooks.months(year, today) })
}

/** The books a club read together before it came here (src/domain/club-past-books.ts). */
object ClubPastBooks {
    /** Most to add at once. */
    const val AT_ONCE = 50
    private const val MOST_IDEAS = 20
    private const val YEARS_BACK = 60

    /** To pick from, this one first. */
    fun years(today: String): List<Int> = today.take(4).toInt().let { now -> (now downTo now - YEARS_BACK).toList() }

    /** Those of a [year] to pick from, 1 to 12: this year's only up to now. */
    fun months(year: Int, today: String): List<Int> = (1..12).filter { year < today.take(4).toInt() || it <= today.substring(5, 7).toInt() }

    fun monthName(month: Int): String = Month.of(month).getDisplayName(TextStyle.FULL, Locale.US)

    /** Of what several members finished, those the club doesn't have yet in any edition: it may have read them together. */
    fun ideas(shared: List<SharedBook>, has: List<SpaceBook>): List<SharedBook> {
        val ids = has.map { it.id }.toSet()
        val titles = has.map { BookTitles.key(it.title) }.toSet()
        return shared.filter { it.book.id !in ids && BookTitles.key(it.book.title) !in titles }.take(MOST_IDEAS)
    }

    /** Under an idea. */
    fun readBy(readers: Int): String = if (readers == 2) "Two of you have read it" else "${Words.formatCount(readers)} of you have read it"

    fun add(books: Int): String = if (books > 0) "Add ${Words.counted(books, "book")}" else "Add books"
}
