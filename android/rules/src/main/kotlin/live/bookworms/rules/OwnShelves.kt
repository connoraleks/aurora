package live.bookworms.rules

/** A shelf of your own, with your copies' ids in your order. */
data class OwnShelf(val id: String, val name: String, val bookIds: List<String>)

/** How the books stand while one shelf of your own is open. One choice for all of them. */
enum class ShelfOrder(val key: String, val label: String, /** What the page says of it. Your own order goes without saying. */ val note: String?) {
    Mine("custom", "My order", null),
    Recent("recent", "Recently updated", "Recently updated first"),
    Title("title", "Title", "Sorted by title"),
    Author("author", "Author", "Sorted by author"),
    Series("series", "Series", "Sorted by series"),
    Rating("rating", "Rating", "Sorted by rating"),
    Finished("finished", "Date finished", "Sorted by date finished"),
    ;

    companion object {
        /** Your own order for a choice this version doesn't know. */
        fun of(key: String?): ShelfOrder = entries.find { it.key == key } ?: Mine
    }
}

sealed interface ShelfName {
    data class Fine(val name: String) : ShelfName
    data class Wrong(val words: String) : ShelfName
}

/** The rules of the shelves you make yourself (src/domain/bookcase.ts and add-to-shelf.ts). */
object OwnShelves {
    const val LONGEST_NAME = 60
    const val USE_MINE = "Use My order"

    /** How many of your books "Add books" shows before you search. */
    private const val PICKS = 30

    /** [books] stand in your own order as they come. */
    fun sorted(books: List<ShelfBook>, order: ShelfOrder): List<ShelfBook> {
        val byChange = compareByDescending<ShelfBook> { it.updatedAt }
        fun title(book: ShelfBook) = Sorting.titleKey(book.about.title)
        return when (order) {
            ShelfOrder.Mine -> books
            ShelfOrder.Recent -> books.sortedWith(byChange)
            ShelfOrder.Title -> books.sortedByText { title(it) }
            ShelfOrder.Author -> books.sortedByText { title(it) }.sortedByText { Arrangement.lastNameFirst(it) }
            ShelfOrder.Series -> books.sortedByText { title(it) }.sortedByText { inSeries(it) }
            ShelfOrder.Rating -> books.sortedByText(compareByDescending { it.rating ?: -1 }) { title(it) }
            ShelfOrder.Finished -> books.sortedWith(compareByDescending<ShelfBook> { it.finishedOn.orEmpty() }.then(byChange))
        }
    }

    /** In reading order within its series, and the books of none after them all. */
    private fun inSeries(book: ShelfBook): String =
        Series.of(book.about)?.let { "0 ${it.key} ${Math.round((it.position ?: 9999.0) * 100).toString().padStart(7, '0')}" } ?: "1"

    /** The name as it's kept, or why it can't be. [taken] are your other shelves' names, and capitals don't tell two apart. */
    fun name(typed: String, taken: List<String>): ShelfName {
        val name = Words.oneLine(typed)
        return when {
            name.isEmpty() -> ShelfName.Wrong("Give the shelf a name.")
            name.length > LONGEST_NAME -> ShelfName.Wrong("Keep shelf names under $LONGEST_NAME characters.")
            taken.any { it.trim().lowercase() == name.lowercase() } -> ShelfName.Wrong("You already have a shelf with that name.")
            else -> ShelfName.Fine(name)
        }
    }

    /**
     * Your books "Add books" offers: those not on the shelf when it was [opened], or what fits [typed].
     * One added a moment ago [fromCatalog] keeps its row among the results below, so it isn't one of these.
     */
    fun <T> picks(typed: String, books: List<T>, opened: Set<String>, fromCatalog: Set<String>, id: (T) -> String, item: (T) -> SearchMatch.Item): List<T> {
        val mine = books.filter { id(it) !in fromCatalog }
        return if (typed.trim().length < SearchMatch.MIN_QUERY) mine.filter { id(it) !in opened }.take(PICKS) else SearchMatch.library(typed, mine, item = item)
    }
}
