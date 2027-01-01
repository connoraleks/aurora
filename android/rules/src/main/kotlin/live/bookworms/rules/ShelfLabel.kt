package live.bookworms.rules

/** What the label under something on a shelf says (src/domain/shelf-label.ts): always two lines, so none is half empty. */
data class ShelfLabel(
    /** Its number in its series, "#2", before the title. */
    val number: String?,
    val title: String,
    val second: SecondLine,
    /** When it was read, at the end of the second line. */
    val end: String?,
    /** Who a lent or borrowed book is with: their face stands before the second line. */
    val who: Person? = null,
) {
    /** A lent or borrowed book's second line where it isn't on a shelf's edge: "With Ana, 34%". */
    val words: String
        get() = when (second) {
            is SecondLine.Stars -> ""
            is SecondLine.Text -> second.text
            is SecondLine.Progress -> Percent.text(second.percent).let { if (who == null) it else "With ${Words.firstName(who.displayName)}, $it" }
        }

    companion object {
        fun book(title: String, author: String?, status: String, percent: Double, rating: Int?, number: String?, year: String?) =
            ShelfLabel(number, title, Bookcase.secondLine(status, percent, rating, author), year)

        fun stack(name: String, count: Int, years: String?) = ShelfLabel(null, name, SecondLine.Text(Words.counted(count, "book")), years)

        /** A book of a series that you don't have. */
        fun missing(title: String, number: Double?) = ShelfLabel(number?.let { "#${Series.number(it)}" }, title, SecondLine.Text("Not in your library"), null)

        /** With the stamp it came with. */
        fun keepsake(keepsake: Keepsake) = ShelfLabel(null, keepsake.label, SecondLine.Text(keepsake.stampName), null)

        /** A stack's own stars: what its rated books have together, to the nearest half. */
        fun rating(ratings: List<Int?>): Int? = ratings.filterNotNull().takeIf { it.isNotEmpty() }?.let { Math.round(it.average()).toInt() }
    }
}
