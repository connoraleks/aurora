package live.bookworms.rules

import kotlinx.serialization.Serializable

/** A copy of yours, as far as an author's page goes. */
data class AuthorCopy(
    val id: String,
    val status: String,
    /** 1 to 10, in half stars. */
    val rating: Int?,
    val bookId: String,
    val coverUrl: String?,
    /** Your copy's own pages, else the book's. */
    val pages: Int?,
    val year: Int?,
    val source: SeriesSource,
)

/** One cover on the page: yours when it has a [status], or one from the catalog. */
@Serializable
data class AuthorTile(
    val key: String,
    val title: String,
    val authors: List<String>,
    val coverUrl: String?,
    /** Null until a catalog book is opened. */
    val bookId: String?,
    val status: String?,
    val rating: Int?,
    val year: Int?,
    /** Its number in the series it's shown in. */
    val position: Double?,
    /** How many of the author's books are read more than this one. */
    val rank: Int,
    /** What the catalog said, for adding the book. */
    val candidate: FoundBook?,
)

@Serializable
data class AuthorSeries(val key: String, val name: String, val read: Int, val total: Int, val tiles: List<AuthorTile>)

@Serializable
data class UpNext(val tile: AuthorTile, val series: String)

@Serializable
data class AuthorNumbers(
    val read: Int,
    val pages: Int,
    /** Your average in stars, to one decimal. Null before you've rated one. */
    val average: Double?,
)

@Serializable
data class AuthorSpace(
    val series: List<AuthorSeries>,
    val standalone: List<AuthorTile>,
    val upNext: UpNext?,
    val numbers: AuthorNumbers,
    /** The covers behind the name. Empty when there are too few for a row. */
    val banner: List<AuthorTile>,
)

enum class AuthorSort(val key: String, val label: String) { MostRead("read", "Most read"), Newest("new", "Newest"), Title("title", "Title") }

/**
 * An author's page as your place in their books (src/domain/author-page.ts): each series in order
 * with yours ticked off, the one to read next, and the ones that stand alone.
 */
object AuthorPage {
    private const val UNRANKED = 1_000_000
    private const val BANNER_MAX = 14
    private const val BANNER_MIN = 5
    private val ARTICLE = Regex("""^(the|a|an)\s+""")
    private val LIVING = Regex("""(\d{4})\s*–\s*""")

    private data class Placed(val key: String, val name: String, val position: Double?, val count: Int?, val confirmed: Boolean)
    private class Group(var name: String, var confirmed: Boolean, var count: Int = 0, val tiles: MutableList<AuthorTile> = mutableListOf())

    /** Books you've finished in each series, by any author: a series can change hands. */
    fun readInSeries(shelf: List<Pair<String, SeriesSource>>): Map<String, Int> =
        shelf.filter { it.first == "finished" }.mapNotNull { Series.of(it.second)?.key }.groupingBy { it }.eachCount()

    private fun same(copy: AuthorCopy, book: FoundBook) =
        book.bookId == copy.bookId || SearchMatch.bookKey(book.title, null) == SearchMatch.bookKey(copy.source.title, null)

    private fun inCatalog(book: FoundBook?): Placed? {
        val name = book?.seriesName?.ifEmpty { null } ?: return null
        return Series.key(name).ifEmpty { null }?.let { Placed(it, name, book.seriesPosition, null, confirmed = true) }
    }

    /**
     * [mine] is your books by the author, the latest touched first, [catalog] theirs, the most
     * read first, and [finished] is [readInSeries] of your whole library.
     */
    fun space(mine: List<AuthorCopy>, catalog: List<FoundBook>, finished: Map<String, Int>): AuthorSpace {
        val groups = LinkedHashMap<String, Group>()
        val loose = mutableListOf<AuthorTile>()
        fun place(tile: AuthorTile, series: Placed?) {
            if (series == null) {
                loose += tile
                return
            }
            val group = groups.getOrPut(series.key) { Group(series.name, series.confirmed) }
            // Your books come first, so the name is the one your Library uses.
            if (series.confirmed && !group.confirmed) {
                group.name = series.name
                group.confirmed = true
            }
            group.count = maxOf(group.count, series.count ?: 0)
            group.tiles += tile
        }

        for (copy in mine) {
            val rank = catalog.indexOfFirst { same(copy, it) }
            val known = catalog.getOrNull(rank)
            // Your own fix ("not in a series" too) wins. The catalog fills in what your copy doesn't say.
            val series = Series.of(copy.source)?.let { Placed(it.key, it.name, it.position, it.count, it.confirmed) }
                ?: if (copy.source.ownSeries == null) inCatalog(known) else null
            val tile = AuthorTile(
                key = copy.id, title = copy.source.title, authors = copy.source.authors, coverUrl = copy.coverUrl, bookId = copy.bookId,
                status = copy.status, rating = copy.rating,
                // When it first came out, which the catalog knows. Your copy may be a later edition.
                year = known?.publishedYear ?: copy.year,
                position = series?.position, rank = if (rank < 0) UNRANKED else rank, candidate = null,
            )
            place(tile, series)
        }
        catalog.forEachIndexed { rank, book ->
            if (mine.any { same(it, book) }) return@forEachIndexed
            val series = inCatalog(book)
            // Another edition of a book that's there already: yours, or one more people read.
            if (series?.position != null && groups[series.key]?.tiles.orEmpty().any { it.position == series.position }) return@forEachIndexed
            val tile = AuthorTile(
                key = book.openLibraryId ?: book.googleBooksId ?: book.isbn13 ?: book.title, title = book.title, authors = book.authors,
                coverUrl = book.coverUrl, bookId = book.bookId, status = book.shelf, rating = null, year = book.publishedYear,
                position = series?.position, rank = rank, candidate = book,
            )
            place(tile, series)
        }

        // One book of a series isn't a row of its own.
        val (alone, rows) = groups.entries.partition { it.value.tiles.size < 2 }
        alone.forEach { (_, group) -> loose += group.tiles.map { it.copy(position = null) } }
        val series = rows.map { (key, group) ->
            val tiles = group.tiles.sortedWith(compareBy<AuthorTile> { it.position ?: UNRANKED.toDouble() }.thenBy { it.rank }.then(byTitle))
            // As the Library counts a series: what the catalog says, or as many as we know of.
            val highest = tiles.maxOf { it.position ?: 0.0 }.coerceAtLeast(0.0).toInt()
            val read = maxOf(finished[key] ?: 0, tiles.count { it.status == "finished" })
            AuthorSeries(key, group.name, read, maxOf(group.count, highest, tiles.size, read), tiles)
            // Yours by latest touched, then the most read. One you're in the middle of leads.
        }.sortedByDescending { row -> row.tiles.any { it.status == "reading" } }

        return AuthorSpace(series, sorted(loose, AuthorSort.MostRead), nextUp(series), numbers(mine), banner(mine, series, loose))
    }

    /** The first book you haven't started of the first series you've got into. Not from one you gave up on. */
    private fun nextUp(series: List<AuthorSeries>): UpNext? = series.firstNotNullOfOrNull { row ->
        val statuses = row.tiles.map { it.status }
        if ("did_not_finish" in statuses || ("finished" !in statuses && "reading" !in statuses)) return@firstNotNullOfOrNull null
        row.tiles.firstOrNull { it.position != null && (it.status == null || it.status == "want_to_read") }?.let { UpNext(it, row.name) }
    }

    private fun numbers(mine: List<AuthorCopy>): AuthorNumbers {
        val read = mine.filter { it.status == "finished" }
        val ratings = mine.mapNotNull { it.rating }.filter { it > 0 }
        return AuthorNumbers(read.size, read.sumOf { it.pages ?: 0 }, if (ratings.isEmpty()) null else Math.round(ratings.average() / 2 * 10) / 10.0)
    }

    /** Your covers first, then the most read. */
    private fun banner(mine: List<AuthorCopy>, series: List<AuthorSeries>, loose: List<AuthorTile>): List<AuthorTile> {
        val order = mine.withIndex().associate { (i, copy) -> copy.id to i - mine.size }
        val tiles = (series.flatMap { it.tiles } + loose).filter { !it.coverUrl.isNullOrEmpty() }.sortedBy { order[it.key] ?: it.rank }.take(BANNER_MAX)
        return if (tiles.size < BANNER_MIN) emptyList() else tiles
    }

    private val byTitle = compareBy<AuthorTile> { it.title.lowercase().replace(ARTICLE, "") }
    private val mostRead = compareBy<AuthorTile> { it.coverUrl.isNullOrEmpty() }.thenBy { it.rank }.then(byTitle)

    /** The standalone books in the order picked. A book without a cover or a year comes after those with one. */
    fun sorted(tiles: List<AuthorTile>, sort: AuthorSort): List<AuthorTile> = when (sort) {
        AuthorSort.Title -> tiles.sortedWith(byTitle)
        AuthorSort.Newest -> tiles.sortedWith(compareByDescending<AuthorTile> { it.year ?: 0 }.then(mostRead))
        AuthorSort.MostRead -> tiles.sortedWith(mostRead)
    }

    /** The cover a long series opens on: the one before the first you haven't read, so your place is in view. */
    fun placeInSeries(series: AuthorSeries): Int {
        if (series.read == 0) return 0
        val next = series.tiles.indexOfFirst { it.status != "finished" }
        return ((if (next < 0) series.tiles.size else next) - 1).coerceAtLeast(0)
    }

    internal fun number(position: Double) = Series.number(Math.round(position * 100) / 100.0)

    /** Under a cover in a series: "3", "4 · Reading", or nothing for one without a number. */
    fun tileLabel(tile: AuthorTile): String =
        listOfNotNull(tile.position?.let(::number), "Reading".takeIf { tile.status == "reading" }).joinToString(" · ")

    /** "The Dark Tower, book 5" */
    fun upNext(next: UpNext): String = next.tile.position?.let { "${next.series}, book ${number(it)}" } ?: next.series

    /** What TalkBack says for a cover: "The Waste Lands, book 3, Read". */
    fun spoken(tile: AuthorTile): String = listOfNotNull(
        tile.title,
        tile.position?.let { "book ${number(it)}" },
        if (tile.status == null) "Not in your library" else SearchMatch.statusLabel(tile.status),
    ).joinToString(", ")

    /** "Born 1947" for someone living, "1835–1910" otherwise. */
    fun life(years: String?): String? {
        if (years.isNullOrEmpty()) return null
        return LIVING.matchEntire(years.trim())?.let { "Born ${it.groupValues[1]}" } ?: years
    }
}
