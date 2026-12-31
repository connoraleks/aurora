package live.bookworms.rules

/** What a club says of the books its members have in common (src/domain/club-shared-books.ts). */
object SharedBooks {
    /** So many before "All 21": one row. */
    const val SHOWN = 4

    private val counts = listOf("", "", "both", "three", "four", "five", "six", "seven", "eight", "nine", "ten")

    fun empty(members: Int): String = if (members < 2) "Once someone joins, the books you've both finished show up here." else "Nothing yet. Finish a book someone here has read and it shows up here."

    /** Who read one, by [names]. */
    fun readers(names: List<String>): String = if (names.isEmpty()) "members" else Words.listed(names)

    /** Goes before the title of the [book]. */
    data class Line(val text: String, val book: SpaceBook)

    /** "All four of you have read", of the one most of them did. Null when that's only a pair of them. */
    fun line(shared: List<SharedBook>, members: Int): Line? {
        val top = shared.firstOrNull() ?: return null
        val readers = top.readers.size
        val word = counts.getOrNull(readers) ?: Words.formatCount(readers)
        return when {
            readers >= members -> Line(if (readers == 2) "Both of you have read" else "All $word of you have read", top.book)
            readers < 3 -> null
            else -> Line("${word.replaceFirstChar(Char::uppercase)} of you have read", top.book)
        }
    }
}
