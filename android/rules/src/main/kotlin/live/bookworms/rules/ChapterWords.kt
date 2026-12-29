package live.bookworms.rules

import java.util.Locale

/** What's said about a book's chapter lists, and how they're typed (ChaptersPanel on the iPhone). */
object ChapterWords {
    /** The text list as you'd type it: "Chapter 3 | 12.5%". */
    fun typed(chapters: List<TextChapter>): String = chapters.joinToString("\n") { "${it.title} | ${percent(it.startPercent)}%" }

    /** The audiobook's: "Chapter 3 | 1:02:03". It always has its hours, because "2:03" would be two of them. */
    fun typedTimes(chapters: List<AudioChapter>): String = chapters.joinToString("\n") {
        val s = it.startSeconds.toInt().coerceAtLeast(0)
        "${it.title} | " + String.format(Locale.US, "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
    }

    private fun percent(place: Double) = (Math.round(place * 100) / 100.0).toString().removeSuffix(".0")

    /** The pages of your copy as typed, in whatever digits. Null when it isn't a number. */
    fun pages(typed: String): Int? = typed.typedWhole()

    /** An audiobook's length as typed, with the digits the website reads. */
    fun length(typed: String): String = typed.typed()

    fun book(count: Int, source: String?): String = if (count == 0) "no chapter list yet." else "${Words.counted(count, "chapter")}, ${from(source)}"

    fun audiobook(count: Int, seconds: Int?, source: String?, asin: String?): String =
        if (count == 0) "no chapter times yet." else "${Words.counted(count, "chapter")}, ${Durations.words(seconds ?: 0)}, ${from(source)}" + asin?.let { " ($it)" }.orEmpty()

    private fun from(source: String?) = when (source) {
        "epub" -> "measured by the Book Worms reader"
        "audnexus" -> "from Audible"
        else -> "typed in by a reader"
    }

    /** What tells one of Audible's editions from another. */
    fun edition(authors: List<String>, narrators: List<String>, seconds: Int?): String = listOfNotNull(
        authors.joinToString().ifEmpty { null },
        narrators.joinToString().ifEmpty { null }?.let { "read by $it" },
        seconds?.let(Durations::words),
    ).joinToString(" · ")
}
