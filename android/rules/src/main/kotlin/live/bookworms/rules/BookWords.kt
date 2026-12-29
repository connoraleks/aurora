package live.bookworms.rules

import java.util.Locale

/** Stars out of five, and how many people gave them. */
data class Rated(val average: Double, val count: Int)

/** What each place says about a book. Null where nobody has rated it. */
data class Ratings(val bookWorms: Rated?, val openLibrary: Rated?, val google: Rated?)

data class HeadlineRating(val average: Double, val count: Int, val source: String)

/** Words and small rules for a book's page (src/domain/book-page.ts and BookPageCopy on the iPhone). */
object BookWords {
    private const val BOOK_WORMS = "Book Worms"
    private const val OPEN_LIBRARY = "Open Library"
    private const val GOOGLE = "Google Books"

    /** "950", "12.4k", "1.3M". */
    fun compactCount(n: Int): String = when {
        n < 1000 -> n.coerceAtLeast(0).toString()
        n < 100_000 -> tenths(Math.round(n / 100.0)) + "k"
        n < 999_950 -> "${Math.round(n / 1000.0)}k"
        else -> tenths(Math.round(n / 100_000.0)) + "M"
    }

    private fun tenths(n: Long) = if (n % 10 == 0L) "${n / 10}" else "${n / 10}.${n % 10}"

    /** "4.1", also "4.0". */
    fun stars(average: Double): String = String.format(Locale.US, "%.1f", average)

    /** The one rating beside the title: the outside source with the most, or our readers' own when there's none. */
    fun headlineRating(ratings: Ratings): HeadlineRating? {
        fun Rated.from(source: String) = HeadlineRating(average, count, source)
        return listOfNotNull(ratings.openLibrary?.from(OPEN_LIBRARY), ratings.google?.from(GOOGLE))
            .filter { it.count > 0 }
            .maxByOrNull { it.count }
            ?: ratings.bookWorms?.from(BOOK_WORMS)
    }

    /** "4.5" and "Book Worms", for each source to name in "About this book". Google only when it's alone. */
    fun ratingChips(ratings: Ratings): List<Pair<String, String>> = listOfNotNull(
        ratings.bookWorms?.let { stars(it.average) to BOOK_WORMS },
        ratings.openLibrary?.takeIf { it.count > 0 }?.let { stars(it.average) to OPEN_LIBRARY },
    ).ifEmpty { listOfNotNull(ratings.google?.let { stars(it.average) to GOOGLE }) }

    /** A finished book's heading, and the line under it when there's something to say. */
    data class FinishedLines(val title: String, val detail: String?)

    /** "Read in 9 days" over "Dec 20 to Dec 28 · 7 sittings" (finish-times.ts). Sittings are the days with a log entry. */
    fun finished(startedOn: String?, finishedOn: String?, logDays: List<String>, today: String): FinishedLines {
        val sittings = logDays.toSet().size.takeIf { it > 1 }?.let { "$it sittings" }
        if (finishedOn == null) return FinishedLines("Finished", sittings)
        val end = shortDay(finishedOn, today)
        val days = startedOn?.let { Days.daysBetween(it, finishedOn) + 1 } ?: 0
        if (startedOn == null || days !in 1..<3650) return FinishedLines("Finished $end", sittings)
        // Both in another year: once is enough.
        val start = if (startedOn.take(4) == finishedOn.take(4)) Days.text(startedOn, "MMM d") else shortDay(startedOn, today)
        return FinishedLines(if (days == 1) "Read in a day" else "Read in $days days", listOfNotNull(if (days == 1) end else "$start to $end", sittings).joinToString(" · "))
    }

    /** Where you were in a log entry: "Page 50", "2h 14m in" or "42%". */
    fun logged(page: Int?, seconds: Int?, percent: Double): String = when {
        page != null -> "Page $page"
        seconds != null -> "${Durations.words(seconds)} in"
        else -> Percent.text(percent)
    }

    /** "+22 pages" since the entry before. */
    fun pagesDelta(page: Int?, previousPage: Int?): String? {
        val more = (page ?: return null) - (previousPage ?: 0)
        return if (more > 0) "+$more ${if (more == 1) "page" else "pages"}" else null
    }

    /**
     * Under a log entry's place: "+22 pages · 42% · Chapter 12 · 25 min". The percent is left out
     * when it's all the entry has ([timed] is one with a time in the audiobook).
     */
    fun logSummary(percent: Double, page: Int?, previousPage: Int?, timed: Boolean, chapter: String?, minutes: Int?): String? = listOfNotNull(
        pagesDelta(page, previousPage),
        if (page != null || timed) Percent.text(percent) else null,
        chapter?.ifEmpty { null },
        minutes?.takeIf { it > 0 }?.let(ReadingTimer::minutesText),
    ).joinToString(" · ").ifEmpty { null }

    /** "Dec 13", with the year only when it isn't this one. */
    fun shortDay(day: String, today: String): String = Days.text(day, if (day.take(4) == today.take(4)) "MMM d" else "MMM d, yyyy")

    /**
     * "1895 · 118 pages · 19 chapters · 3h 31m audio". Each fact stays whole, and a line that
     * wraps starts with the dot.
     */
    fun meta(year: Int?, pages: Int?, chapters: Int?, audioSeconds: Int?): String? = listOfNotNull(
        year?.toString(),
        pages?.takeIf { it > 0 }?.let { "${Words.formatCount(it)} pages" },
        chapters?.takeIf { it > 0 }?.let { if (it == 1) "1 chapter" else "$it chapters" },
        audioSeconds?.takeIf { it > 0 }?.let { "${Durations.words(it)} audio" },
    ).joinToString(" ·\u00a0") { it.replace(' ', '\u00a0') }.ifEmpty { null }

    /** "Page 120 of 310" or "2h 14m of 8h 2m" for your last entry, and just "read" when that isn't known. */
    fun place(page: Int?, seconds: Int?, totalPages: Int?, totalSeconds: Int?, audiobook: Boolean): String = when {
        page != null && (totalPages ?: 0) > 0 -> "Page $page of $totalPages"
        seconds != null && (totalSeconds ?: 0) > 0 -> "${Durations.words(seconds)} of ${Durations.words(totalSeconds!!)}"
        else -> if (audiobook) "listened" else "read"
    }

    /** The note after a book changes shelves, with Undo beside it. */
    fun moved(status: String): String = if (status == "finished") "Finished. Nice one!" else "Moved to ${Bookcase.title(status)}"
}
