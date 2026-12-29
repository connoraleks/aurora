package live.bookworms.rules

import java.time.Instant

/** A copy in your library, as far as its shelf and place there depend on it. */
data class ShelfBook(val id: String, val status: String, val updatedAt: String, val finishedOn: String?)

/** One shelf of the Library, with its books' ids in order. */
data class ShelfSection(val key: String, val title: String, val ids: List<String>)

/** What stands under a book: your stars (1 to 10 halves), how far you are, or the author. */
sealed interface SecondLine {
    data class Stars(val rating: Int) : SecondLine
    data class Progress(val percent: Double) : SecondLine
    data class Text(val text: String) : SecondLine
}

/** How a library stands on its shelves (src/domain/arrangement.ts and shelf-label.ts). */
object Bookcase {
    private val shelves = listOf(
        "reading" to "Reading now",
        "finished" to "Read",
        "want_to_read" to "Want to read",
        "did_not_finish" to "Didn't finish",
    )

    /** What a status is called, everywhere it's named. */
    fun title(status: String): String = shelves.firstOrNull { it.first == status }?.second ?: status

    /** The latest change first. */
    private val byChange = compareByDescending<ShelfBook> { it.updatedAt }

    /** The latest finished first, and books without a date last. */
    private val byFinish = compareByDescending<ShelfBook> { it.finishedOn.orEmpty() }.then(byChange)

    /**
     * One shelf per status. A shelf without books is left out, and so is a book whose status
     * only a newer version knows.
     */
    fun byStatus(books: List<ShelfBook>): List<ShelfSection> {
        val at = books.groupBy { it.status }
        return shelves.mapNotNull { (status, title) ->
            at[status]?.let { on -> ShelfSection(status, title, on.sortedWith(if (status == "finished") byFinish else byChange).map { it.id }) }
        }
    }

    /**
     * Home's order for the books you're reading: the one you were last in first, then the latest
     * change. The first is Home's main book.
     */
    fun <T> byRecentActivity(books: List<T>, lastActiveAt: (T) -> String?, updatedAt: (T) -> String): List<T> = books.sortedWith(
        compareByDescending<T> { lastActiveAt(it)?.let(Days::instant) ?: Instant.MIN }.thenByDescending { Days.instant(updatedAt(it)) },
    )

    fun secondLine(status: String, percent: Double, rating: Int?, author: String?): SecondLine = when {
        status == "reading" -> SecondLine.Progress(percent)
        rating != null -> SecondLine.Stars(rating)
        else -> SecondLine.Text(author.orEmpty())
    }
}
