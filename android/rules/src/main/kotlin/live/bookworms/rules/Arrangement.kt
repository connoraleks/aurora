package live.bookworms.rules

/** The order of the books on each shelf. [Mine] is your own order, and by date until you move a book. */
enum class InsideOrder(val key: String, val label: String, internal val note: String) {
    Mine("mine", "My order", ""),
    Recent("recent", "Recently updated", "Recently updated first"),
    Title("title", "Title", "Sorted by title"),
    Rating("rating", "Rating", "Sorted by rating"),
}

/** What the Library is cut into. Your own order lives on a status, a year or a shelf of yours, and a series is always in reading order. */
enum class GroupBy(val key: String, val label: String, val orders: List<InsideOrder>) {
    Status("status", "Status", InsideOrder.entries),
    Year("year", "Year read", InsideOrder.entries),
    Series("series", "Series", emptyList()),
    Author("author", "Author", InsideOrder.entries - InsideOrder.Mine),
    Genre("genre", "Genre", InsideOrder.entries - InsideOrder.Mine),
    Shelves("shelves", "My shelves", InsideOrder.entries),
}

/** Why a book can't be put where you like, and the arrangement where it could. */
data class OrderOffer(
    val why: String,
    val button: String,
    val arrangement: LibraryArrangement,
    /** The same shelves in your own order, so a dropped book can also go where it was dropped. */
    val places: Boolean,
)

data class LibraryArrangement(
    val by: GroupBy = GroupBy.Status,
    val order: InsideOrder = InsideOrder.Mine,
    /** Every series with two or more books on a shelf shows as one stack. */
    val stackSeries: Boolean = false,
) {
    /** With an order it offers, so that an old choice still works. */
    val normalized: LibraryArrangement get() = if (by.orders.isEmpty() || order in by.orders) this else copy(order = by.orders.first())

    /** What's kept on the phone, "series.recent.1". */
    val text: String get() = "${by.key}.${order.key}.${if (stackSeries) 1 else 0}"

    /** Null in your own order. */
    fun offer(): OrderOffer? {
        val now = normalized
        return when {
            InsideOrder.Mine !in now.by.orders -> OrderOffer("Grouped by ${now.by.label.lowercase()}", "Group by ${GroupBy.Status.label}", LibraryArrangement(stackSeries = stackSeries), places = false)
            now.order == InsideOrder.Mine -> null
            else -> OrderOffer(now.order.note, "Use My order", now.copy(order = InsideOrder.Mine), places = true)
        }
    }

    companion object {
        /** What was kept. Anything unreadable is how a Library starts. */
        fun parse(kept: String?): LibraryArrangement {
            val parts = kept.orEmpty().split(".")
            val by = GroupBy.entries.find { it.key == parts[0] } ?: return LibraryArrangement()
            val order = InsideOrder.entries.find { it.key == parts.getOrNull(1) } ?: InsideOrder.Mine
            return LibraryArrangement(by, order, parts.getOrNull(2) == "1").normalized
        }
    }
}

/** One shelf of the Library, with its books' ids in order. */
data class ShelfSection(
    val key: String,
    val title: String,
    val ids: List<String>,
    val series: SeriesNote? = null,
    /** Shown in place of how many books there are ("4 series"). */
    val count: String? = null,
)

/**
 * Your Library cut into shelves (src/domain/arrangement.ts, which says why). Every arrangement
 * keeps Reading now first, and Want to read and Didn't finish last: what you group by is how the
 * books you've read are cut. An empty shelf is left out, and so is a book whose status only a
 * newer version knows.
 */
object Arrangement {
    private val SPACES = Regex("""\s+""")
    private val NOT_A_LETTER = Regex("""[^\p{L}\p{N}]+""")

    /** The latest change first. */
    private val byChange = compareByDescending<ShelfBook> { it.updatedAt }

    /** The latest finished first, and books without a date last. */
    private val byFinish = compareByDescending<ShelfBook> { it.finishedOn.orEmpty() }.then(byChange)

    fun sections(
        library: List<ShelfBook>,
        arrangement: LibraryArrangement,
        missing: Map<String, List<MissingBook>> = emptyMap(),
        shelves: List<OwnShelf> = emptyList(),
    ): List<ShelfSection> {
        val (by, order, stackSeries) = arrangement.normalized
        val books = library.filter { Bookcase.knows(it.status) }
        val read = books.filter(::isRead)
        return when (by) {
            GroupBy.Status -> around(books, order, listOfNotNull(readShelf(read, order)))
            GroupBy.Year -> around(books, order, years(read, order))
            GroupBy.Series -> around(books, if (order == InsideOrder.Mine) order else InsideOrder.Recent, series(books, stackSeries, missing))
            GroupBy.Author -> around(books, order, authors(read, order))
            GroupBy.Genre -> around(books, order, genres(read, order))
            GroupBy.Shelves -> own(books, order, shelves)
        }
    }

    /** All you have of one series, whatever you did with it, in reading order. Null without any. */
    fun ofSeries(key: String, library: List<ShelfBook>, missing: Map<String, List<MissingBook>> = emptyMap()): ShelfSection? =
        SeriesShelves.of(library.filter { Bookcase.knows(it.status) }, missing).first.find { it.note.key == key }?.let { section("series-$key", it.name, it.books).copy(series = it.note) }

    private fun isRead(book: ShelfBook) = book.status == "finished"

    private fun section(key: String, title: String, books: List<ShelfBook>) = ShelfSection(key, title, books.map { it.id })

    private fun around(books: List<ShelfBook>, order: InsideOrder, between: List<ShelfSection>): List<ShelfSection> {
        fun shelf(status: String) = books.filter { it.status == status }.ifEmpty { null }?.let { on ->
            section(status, Bookcase.title(status), if (order == InsideOrder.Mine) on.sortedWith(byChange).sortedBy { it.libraryPlace } else inOrder(on, order))
        }
        return listOfNotNull(shelf("reading")) + between + listOfNotNull(shelf("want_to_read"), shelf("did_not_finish"))
    }

    /** "Recently updated" leads with what you finished last where every book is read. */
    private fun inOrder(books: List<ShelfBook>, order: InsideOrder): List<ShelfBook> = when (order) {
        InsideOrder.Title -> books.sortedByText { Sorting.titleKey(it.about.title) }
        InsideOrder.Rating -> books.sortedByText(compareByDescending { it.rating ?: -1 }) { Sorting.titleKey(it.about.title) }
        InsideOrder.Mine, InsideOrder.Recent -> books.sortedWith(if (books.all(::isRead)) byFinish else byChange)
    }

    private fun readShelf(read: List<ShelfBook>, order: InsideOrder): ShelfSection? = read.ifEmpty { null }?.let {
        section("finished", Bookcase.title("finished"), if (order == InsideOrder.Mine) read.sortedWith(byFinish).sortedBy { it.readPlace } else inOrder(read, order))
    }

    private fun years(read: List<ShelfBook>, order: InsideOrder): List<ShelfSection> =
        read.groupBy { it.finishedOn?.take(4)?.toIntOrNull() }.entries.sortedByDescending { it.key ?: Int.MIN_VALUE }.map { (year, books) ->
            section(
                "finished-${year ?: "undated"}",
                if (year == null) "Read, date unknown" else "Read in $year",
                if (order == InsideOrder.Mine) books.sortedWith(byFinish).sortedBy { it.libraryPlace } else inOrder(books, order),
            )
        }

    /** A series' line and its missing books count every book of it, and its shelf shows the read ones. */
    private fun series(books: List<ShelfBook>, stacked: Boolean, missing: Map<String, List<MissingBook>>): List<ShelfSection> {
        val (all, alone) = SeriesShelves.of(books, missing)
        val shelves = all.mapNotNull { shelf -> shelf.books.filter(::isRead).ifEmpty { null }?.let { section("series-${shelf.note.key}", shelf.name, it).copy(series = shelf.note) } }
        val together = when {
            shelves.isEmpty() -> emptyList()
            stacked -> listOf(ShelfSection("series", "Series", shelves.flatMap { it.ids }, count = "${shelves.size} series"))
            else -> shelves
        }
        return together + listOfNotNull(alone.filter(::isRead).ifEmpty { null }?.let { section("standalone", if (shelves.isEmpty()) "No series found yet" else "Not in a series", it) })
    }

    private fun author(book: ShelfBook) = book.about.authors.firstOrNull()?.trim().orEmpty()

    internal fun lastNameFirst(book: ShelfBook): String = author(book).let { "${it.split(SPACES).last()} $it".lowercase() }

    /** Authors with two or more books, the most first, and then by last name. */
    private fun authors(read: List<ShelfBook>, order: InsideOrder): List<ShelfSection> {
        val groups = read.groupBy { author(it).lowercase() }
        val shelves = groups.filter { (name, books) -> name.isNotEmpty() && books.size >= 2 }.entries.toList()
            .sortedByText(compareByDescending { it.value.size }) { (_, books) -> lastNameFirst(books[0]) }
        val shelved = shelves.map { it.key }.toSet()
        val rest = read.filter { author(it).lowercase() !in shelved }
        return shelves.map { (name, books) -> section("author-${name.replace(NOT_A_LETTER, "-")}", author(books[0]), inOrder(books, order)) } +
            listOfNotNull(rest.ifEmpty { null }?.let { section("author-single", if (shelves.isEmpty()) "Authors" else "One book each", inOrder(it, order)) })
    }

    /** The genre with the most books first. */
    private fun genres(read: List<ShelfBook>, order: InsideOrder): List<ShelfSection> {
        val (known, none) = read.partition { it.genre != null }
        val shelves = known.groupBy { it.genre!! }.entries
            .sortedWith(compareByDescending<Map.Entry<String, List<ShelfBook>>> { it.value.size }.thenBy { (slug) -> Genres.all.indexOfFirst { it.slug == slug } })
            .map { (slug, books) -> section("genre-$slug", Genres.label(slug) ?: slug, inOrder(books, order)) }
        return shelves + listOfNotNull(none.ifEmpty { null }?.let { section("genre-none", if (shelves.isEmpty()) "No genres found yet" else "No genre yet", inOrder(it, order)) })
    }

    /** Your shelves hold what you put on them, whatever its status, and the status shelves the books on none. */
    private fun own(books: List<ShelfBook>, order: InsideOrder, shelves: List<OwnShelf>): List<ShelfSection> {
        val byId = books.associateBy { it.id }
        val filled = shelves.mapNotNull { shelf -> shelf.bookIds.mapNotNull(byId::get).ifEmpty { null }?.let { shelf to it } }
        val shelved = filled.flatMap { (_, on) -> on.map { it.id } }.toSet()
        val rest = books.filter { it.id !in shelved }
        val between = filled.map { (shelf, on) -> section("shelf-${shelf.id}", shelf.name, if (order == InsideOrder.Mine) on else inOrder(on, order)) } +
            listOfNotNull(rest.filter(::isRead).ifEmpty { null }?.let { section("unshelved", if (filled.isEmpty()) "No shelves yet" else "Not on a shelf", inOrder(it, order)) })
        return around(rest, order, between)
    }
}
