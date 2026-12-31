package live.bookworms.rules

/** A book of a series that isn't in your library. */
data class MissingBook(val id: String, val title: String, val coverUrl: String?, val position: Double?)

/** What a series' shelf says beside its books. */
data class SeriesNote(val key: String, val summary: String, val missing: List<MissingBook>)

/** The library as one shelf per series, and the books in none (src/domain/series-shelf.ts, which says why). */
internal object SeriesShelves {
    /** Its [keys] are those of every name the catalog has for the series. */
    class Shelf(val note: SeriesNote, val name: String, val books: List<ShelfBook>, val keys: Set<String>)

    private class Item(val book: ShelfBook, val placement: SeriesPlacement) {
        val position get() = placement.position
    }

    private const val LAST = 1e9

    /** A series being read comes first, then the one touched last. */
    fun of(books: List<ShelfBook>, missing: Map<String, List<MissingBook>>): Pair<List<Shelf>, List<ShelfBook>> {
        val alone = mutableListOf<ShelfBook>()
        val groups = LinkedHashMap<String, MutableList<Item>>()
        for (book in books) {
            val placement = Series.of(book.about)
            if (placement == null) alone += book else groups.getOrPut(placement.key) { mutableListOf() } += Item(book, placement)
        }
        val shelves = groups.map { (key, items) -> shelf(key, items, missing) }
            .sortedByText(compareByDescending<Shelf> { shelf -> shelf.books.any { it.status == "reading" } }.thenByDescending { shelf -> shelf.books.maxOf { it.updatedAt } }) {
                Sorting.withoutArticle(it.name)
            }
        return shelves to alone.sortedByDescending { it.updatedAt }
    }

    private fun shelf(key: String, unsorted: List<Item>, missing: Map<String, List<MissingBook>>): Shelf {
        val items = unsorted.sortedByText(compareBy { it.position ?: LAST }) { Sorting.withoutArticle(it.book.about.title) }
        val places = items.mapNotNull { it.position }.toSet()
        val titles = items.map { it.book.about.title.lowercase() }.toSet()
        val keys = setOf(key) + unsorted.map { Series.stated(it.book.about)?.key ?: key }
        val gaps = keys.flatMap { missing[it].orEmpty() }
            .filter { (it.position == null || it.position !in places) && it.title.lowercase() !in titles }
            .sortedByText(compareBy { it.position ?: LAST }) { Sorting.withoutArticle(it.title) }
        val name = (unsorted.firstOrNull { it.placement.confirmed } ?: unsorted.first()).placement.name
        return Shelf(SeriesNote(key, summary(items, gaps, unsorted.maxOf { it.placement.count ?: 0 }), gaps), name, items.map { it.book }, keys)
    }

    /** "2 of 5 read · Next up: Oathbringer". */
    private fun summary(items: List<Item>, missing: List<MissingBook>, count: Int): String {
        class Slot(val position: Double?, val title: String, val book: ShelfBook?)

        val read = items.count { it.book.status == "finished" }
        val highest = (items.mapNotNull { it.position } + missing.mapNotNull { it.position }).maxOrNull() ?: 0.0
        val total = maxOf(count, highest.toInt(), items.size + missing.size)
        val start = "$read of $total read"
        if (read >= total) return "$start · All caught up"
        val slots = (items.map { Slot(it.position, it.book.about.title, it.book) } + missing.map { Slot(it.position, it.title, null) })
            .sortedByText(compareBy { it.position ?: LAST }) { Sorting.withoutArticle(it.title) }
        slots.firstOrNull { it.book?.status == "reading" }?.let {
            val percent = Percent.whole(it.book!!.percent)
            return "$start · Reading ${it.title}${if (percent > 0) " ($percent%)" else ""}"
        }
        val next = slots.firstOrNull { it.book == null || it.book.status == "want_to_read" } ?: return start
        return "$start · Next up: ${next.position?.let { "#${Series.number(it)} " }.orEmpty()}${next.title}"
    }
}
