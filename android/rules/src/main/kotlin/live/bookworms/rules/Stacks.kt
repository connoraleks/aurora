package live.bookworms.rules

/** A stack you made, or one that Stack series makes of a series. */
sealed interface StackRef {
    data class Own(val id: String) : StackRef

    /** [key] is the series' ([Series.key]). */
    data class OfSeries(val key: String) : StackRef
}

/** What stands in one place on a shelf. */
sealed interface OnShelf {
    data class Book(val id: String) : OnShelf
    data class Stack(val ref: StackRef, val name: String, /** In the stack's order. */ val ids: List<String>) : OnShelf
}

/** So many of a shelf's books are in a stack that stands on the shelf with the key [home]. */
data class Elsewhere(val ref: StackRef, val name: String, val count: Int, val home: String)

data class StackedShelf(val on: List<OnShelf>, val elsewhere: List<Elsewhere>)

/** How one cover of a stack stands: [scale] and [shift] are shares of the tile's width, [tilt] is in degrees. */
data class Fan(val scale: Double, val shift: Double, val tilt: Double)

/**
 * Books stacked under one name (src/domain/bookcase.ts, which says why). A stack stands once: with
 * Read cut into years that's the year of its latest finish, and the other years say where their
 * books are.
 */
object Stacks {
    /** How many of its covers a stack shows. */
    const val MOST_COVERS = 3

    /** Shelves of a status or a year. Only there do your own stacks stand, for they hold books of one status. */
    fun standOn(section: String): Boolean = section == "finished" || section.startsWith("finished-") || section in setOf("reading", "want_to_read", "did_not_finish")

    /** For each of the [sections] what stands on it. [names] are your stacks' by id. A book whose stack has none there stands by itself. */
    fun layout(sections: List<ShelfSection>, books: List<ShelfBook>, names: Map<String, String>, stackSeries: Boolean): List<StackedShelf> {
        val byId = books.associateBy { it.id }
        val shelves = sections.map { section -> section to section.ids.mapNotNull(byId::get) }
        val placements = if (stackSeries) shelves.flatMap { it.second }.distinctBy { it.id }.associate { it.id to Series.of(it.about) } else emptyMap()
        // Your own that are exactly one series: Stack series takes those over.
        val given = if (stackSeries) {
            shelves.flatMap { it.second }.distinctBy { it.id }.filter { it.stackId in names }.groupBy { it.stackId }.filterValues { sharedSeries(it) != null }.keys
        } else {
            emptySet()
        }

        fun stackOf(book: ShelfBook, section: String): Pair<StackRef, String>? {
            val own = book.stackId
            if (own != null && own in names && own !in given && standOn(section)) return StackRef.Own(own) to names.getValue(own)
            if (!stackSeries || section == "reading" || section.startsWith("series-")) return null
            return placements[book.id]?.let { StackRef.OfSeries(it.key) to it.name }
        }

        // Stacks reach across the years. Every other shelf keeps to itself.
        fun slot(section: String, ref: StackRef) = (if (section.startsWith("finished")) "finished" else section) to ref

        val members = HashMap<Pair<String, StackRef>, MutableList<ShelfBook>>()
        val homes = HashMap<Pair<String, StackRef>, String>()
        for ((section, on) in shelves) for (book in on) {
            val at = slot(section.key, stackOf(book, section.key)?.first ?: continue)
            members.getOrPut(at) { mutableListOf() } += book
            homes.putIfAbsent(at, section.key)
        }
        return shelves.map { (section, on) ->
            val standing = mutableListOf<OnShelf>()
            val elsewhere = LinkedHashMap<StackRef, Elsewhere>()
            val placed = HashSet<StackRef>()
            for (book in on) {
                val (ref, called) = stackOf(book, section.key) ?: (null to "")
                val at = ref?.let { slot(section.key, it) }
                val together = members[at].orEmpty()
                if (ref == null || together.size < 2) {
                    standing += OnShelf.Book(book.id)
                    continue
                }
                // A series goes by its confirmed name over a title's guess.
                val name = if (ref is StackRef.OfSeries) sharedSeries(together) ?: called else called
                val home = homes.getValue(at!!)
                if (home != section.key) {
                    elsewhere[ref] = Elsewhere(ref, name, (elsewhere[ref]?.count ?: 0) + 1, home)
                } else if (placed.add(ref)) {
                    val inOrder = if (ref is StackRef.OfSeries) OwnShelves.sorted(together, ShelfOrder.Series) else order(together)
                    standing += OnShelf.Stack(ref, name, inOrder.map { it.id })
                }
            }
            StackedShelf(standing, elsewhere.values.toList())
        }
    }

    /**
     * Your own order once you've arranged the stack, with books added since last. Until then a series
     * is in reading order, read books as you finished them, and others as their shelf has them.
     */
    fun order(books: List<ShelfBook>): List<ShelfBook> {
        val natural = when {
            sharedSeries(books) != null -> OwnShelves.sorted(books, ShelfOrder.Series)
            books.all { it.status == "finished" } -> books.sortedWith(compareBy({ it.finishedOn.orEmpty() }, { it.updatedAt }))
            else -> books.sortedByDescending { it.updatedAt }.sortedBy { it.libraryPlace }
        }
        return natural.sortedBy { it.stackPlace.takeIf { place -> place > 0 } ?: Int.MAX_VALUE }
    }

    /** "2024–26" when they were read over more than one year, and "1999–2003" across a century. */
    fun years(books: List<ShelfBook>): String? {
        val years = books.filter { it.status == "finished" }.mapNotNull { it.finishedOn?.take(4)?.toIntOrNull() }
        val first = years.minOrNull() ?: return null
        val last = years.max()
        return when {
            first == last -> null
            first / 100 == last / 100 -> "$first–${last.toString().drop(2)}"
            else -> "$first–$last"
        }
    }

    /** The series all of them are in, as a confirmed one of them spells it. */
    fun sharedSeries(books: List<ShelfBook>): String? {
        val placements = books.map { Series.of(it.about) ?: return null }
        val first = placements.firstOrNull() ?: return null
        return if (placements.all { it.key == first.key }) (placements.find { it.confirmed } ?: first).name else null
    }

    /** What a new one is called: their series, else their author. */
    fun name(books: List<ShelfBook>): String {
        sharedSeries(books)?.let { return it }
        val authors = books.map { it.about.authors.firstOrNull()?.trim().orEmpty() }.distinct()
        return authors.singleOrNull()?.ifEmpty { null } ?: "Stack"
    }

    /** "3 more in your “Dune” stack, under Read in 2026". [alone] when nothing else stands on this shelf. */
    fun elsewhere(name: String, count: Int, alone: Boolean, home: String?, kind: BookKind? = null): String {
        val books = when {
            !alone -> "${Words.formatCount(count)} more"
            kind == BookKind.Comics -> Words.counted(count, "comic")
            else -> Words.counted(count, "book")
        }
        return "$books in your “$name” stack${home?.let { ", under $it" }.orEmpty()}"
    }

    /** [back] counts from the cover in front. Each further one is smaller and leans right, so they all touch the shelf. */
    fun fan(back: Int): Fan = Fan(scale = 0.84 - back * 0.03, shift = back * 0.06, tilt = back * 2.5)

    /** How much of a cover's place those take, from its lower left corner. */
    const val OUTLINE_WIDE = 0.95f
    const val OUTLINE_TALL = 0.84f
}
