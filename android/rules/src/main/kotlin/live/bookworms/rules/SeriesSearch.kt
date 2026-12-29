package live.bookworms.rules

import kotlinx.serialization.Serializable

/** A series of books as Search lists it. */
@Serializable
data class BookSeries(
    /** [Series.key] of its name. */
    val key: String,
    val name: String,
    val author: String? = null,
    /** How many books it has, as far as anyone knows. */
    val count: Int = 0,
    /** Its first few in reading order, for the stack of covers. */
    val books: List<Cover> = emptyList(),
    /** How many of them are yours. */
    val libraryCount: Int = 0,
) {
    @Serializable
    data class Cover(val title: String, val authors: List<String> = emptyList(), val coverUrl: String? = null)
}

/** A series' page: its books in reading order, yours marked. */
data class SeriesSpace(val tiles: List<AuthorTile> = emptyList()) {
    /** How many of them are in your library. */
    val mine: Int = tiles.count { it.status != null }

    /** The ones you could add, in order. */
    val missing: List<AuthorTile> = tiles.filter { it.status == null && it.candidate != null }
}

/** Series in Search: the ones among your own books, then the catalog's (src/domain/series-search.ts). */
object SeriesSearch {
    /** The covers in a series' stack. */
    const val COVERS = 3

    /** More than this at once, and the page asks first. */
    const val ADD_ASKS = 10

    /** The most one press adds. */
    const val ADD_MOST = 60

    /** Best fit first, in the order given when they fit as well. A "series" of one book is left out: it's a book. */
    fun rank(query: String, series: List<BookSeries>, limit: Int = 8): List<BookSeries> =
        SearchMatch.best(series.filter { it.count > 1 }, limit) { one ->
            // An exact name, then names, then authors.
            when (val fit = SearchMatch.score(query, one.name, listOf(one.author))) {
                4 -> 3
                3 -> 2
                else -> fit
            }
        }

    /** The series among your own books, which come the latest touched first. */
    fun library(query: String, shelf: List<AuthorCopy>, limit: Int = 12): List<BookSeries> {
        val all = shelf.mapNotNull { copy -> Series.of(copy.source)?.let { it to copy } }.groupBy { it.first.key }.map { (key, filed) ->
            val inOrder = filed.sortedBy { it.first.position ?: Double.MAX_VALUE }.map { it.second }
            BookSeries(
                key, filed.first().first.name, inOrder.first().source.authors.firstOrNull(),
                count = maxOf(filed.maxOf { maxOf(it.first.count ?: 0, it.first.position?.toInt() ?: 0) }, filed.size),
                books = inOrder.take(COVERS).map { BookSeries.Cover(it.source.title, it.source.authors, it.coverUrl) },
                libraryCount = filed.size,
            )
        }
        return rank(query, all, limit)
    }

    private fun same(a: BookSeries, b: BookSeries) =
        a.key == b.key && (a.author.isNullOrEmpty() || b.author.isNullOrEmpty() || AuthorSearch.key(a.author) == AuthorSearch.key(b.author))

    /** Yours first, then the catalog's that aren't there yet. The catalog knows how many books yours has, and covers for its stack. */
    fun merge(mine: List<BookSeries>, catalog: List<BookSeries>, limit: Int): List<BookSeries> {
        val left = catalog.toMutableList()
        val yours = mine.map { one ->
            val known = left.find { same(it, one) } ?: return@map one
            left -= known
            one.copy(count = maxOf(one.count, known.count), books = if (known.books.size > one.books.size) known.books else one.books)
        }
        return (yours + left.map { it.copy(libraryCount = 0) }).take(limit)
    }

    /** "Frank Herbert · 6 books · 1 in your library" */
    fun line(series: BookSeries): String =
        listOfNotNull(series.author?.ifEmpty { null }, countLine(series.count, series.libraryCount)).joinToString(" · ")

    /** "6 books · 2 in your library" */
    fun countLine(books: Int, mine: Int): String = listOfNotNull(Words.counted(books, "book"), "$mine in your library".takeIf { mine > 0 }).joinToString(" · ")

    /**
     * The books of the series [name], from your shelf and the catalog's [found], the most read
     * first. Your copy counts when your library files it here, or when it's one of the series'
     * books by title.
     */
    fun space(name: String, author: String?, shelf: List<AuthorCopy>, found: List<FoundBook>): SeriesSpace {
        val key = Series.key(name)
        val by = author?.let(AuthorSearch::key)?.ifEmpty { null }
        val foundKeys = found.map { SearchMatch.bookKey(it.title, it.authors.firstOrNull()) }
        val mine = shelf.mapNotNull { copy ->
            // "Not in a series" is your own word on it.
            if (copy.source.ownSeries == "") return@mapNotNull null
            val filed = Series.of(copy.source)?.takeIf { it.key == key }
            val own = SearchMatch.bookKey(copy.source.title, copy.source.authors.firstOrNull())
            val listed = found.withIndex().firstOrNull { (i, book) -> book.bookId == copy.bookId || foundKeys[i] == own }?.value
            if (listed == null) {
                if (filed == null) return@mapNotNull null
                // Another author's copy stays when its place is free: a series can change hands.
                val theirs = by == null || copy.source.authors.any { AuthorSearch.key(it) == by }
                if (!theirs && filed.position != null && found.any { it.seriesPosition == filed.position }) return@mapNotNull null
            }
            copy.copy(source = copy.source.copy(titleSeries = null, ownSeries = name, ownPosition = filed?.position ?: listed?.seriesPosition))
        }
        val space = AuthorPage.space(mine, found.map { it.copy(seriesName = name) }, emptyMap())
        return SeriesSpace(space.series.flatMap { it.tiles } + space.standalone)
    }

    /** "2. Dune Messiah": a book on its series' page. One without a number is just its title. */
    fun numbered(tile: AuthorTile): String = tile.position?.let { "${AuthorPage.number(it)}. ${tile.title}" } ?: tile.title

    /** "Add the other 4 books", or null when there's none to add. */
    fun addRestLabel(mine: Int, missing: Int): String? = when {
        missing == 0 -> null
        mine == 0 -> if (missing == 1) "Add the book" else "Add all $missing books"
        else -> if (missing == 1) "Add the other book" else "Add the other $missing books"
    }
}
