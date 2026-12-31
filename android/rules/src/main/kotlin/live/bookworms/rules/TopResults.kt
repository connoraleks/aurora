package live.bookworms.rules

/** The kinds in Search's one list, in the order they stand when they fit equally well. [most] is how many it takes. */
enum class TopKind(val most: Int) { Library(5), Series(3), Book(8), Author(3), Comic(3), Club(3), Person(3), Place(2) }

data class TopEntry<out T>(
    val item: T,
    /** How well it fits, as [SearchMatch.score] says it. */
    val score: Int,
    /** Yours already. Goes before a stranger that fits as well. */
    val own: Boolean = false,
)

/** What one kind has, the best first. */
data class TopGroup<out T>(val kind: TopKind, val entries: List<TopEntry<T>>)

/**
 * Search's "Top Results": the best of every kind in one list, so nobody has to say first what
 * they're looking for (src/domain/top-results.ts).
 */
object TopResults {
    /** Fewer readers than this, and an author the catalog found is probably a namesake of what you meant. */
    private const val KNOWN_READS = 500

    private class Line<T>(val rank: Int, val entries: List<TopEntry<T>>) {
        fun rest() = Line(rank, entries.drop(1))
    }

    private val best = compareByDescending<Line<*>> { it.entries.first().score }.thenByDescending { it.entries.first().own }.thenBy { it.rank }

    /**
     * Each kind's best match leads, best fit first. A kind that only fits by the way (an author's
     * books, when you typed their name) waits. After those comes the rest, always the kind whose
     * next one fits best. Within a kind the order it came in stays.
     */
    fun <T> list(groups: List<TopGroup<T>>): List<T> {
        val lines = groups.filter { it.entries.isNotEmpty() }.map { Line(it.kind.ordinal, it.entries.take(it.kind.most)) }
        val (leading, waiting) = lines.partition { it.entries.first().score >= 2 }
        val rest = (leading.map { it.rest() } + waiting).filter { it.entries.isNotEmpty() }.toMutableList()
        return buildList {
            leading.sortedWith(best).forEach { add(it.entries.first().item) }
            while (rest.isNotEmpty()) {
                val next = rest.minWith(best)
                add(next.entries.first().item)
                rest -= next
                next.rest().takeIf { it.entries.isNotEmpty() }?.let { rest += it }
            }
        }
    }

    /** A catalog's find: what it found it by may not be in the title, but it fits. */
    fun foundScore(query: String, title: String, others: List<String?> = emptyList()): Int = maxOf(1, SearchMatch.score(query, title, others))

    /**
     * A last name alone is how people ask for an author, so it counts as much as the start of a
     * title. One hardly anybody reads waits behind everything else, unless you have their books or
     * typed their whole name.
     */
    fun authorScore(query: String, author: Author): Int {
        val fit = maxOf(1, AuthorSearch.match(query, author.name))
        val typed = SearchMatch.words(query)
        val words = SearchMatch.words(author.name)
        val score = if (words.size > typed.size && words.takeLast(typed.size) == typed) maxOf(3, fit) else fit
        return when {
            author.libraryCount > 0 || (author.reads ?: 0) >= KNOWN_READS -> score
            score == 4 && typed.size > 1 -> score
            else -> 1
        }
    }

    /** Somebody on Book Worms, by their name or their @username. */
    fun personScore(query: String, name: String, username: String): Int = maxOf(foundScore(query, name), SearchMatch.score(query.trimStart().removePrefix("@"), username))

    /**
     * The author to add when you typed a book's or a series' title: "dune" also offers Frank
     * Herbert. Null when an author fits already ([fits] is how well each does), or no title starts
     * with what you typed. [titles] are the scores and authors of your books, the catalog's and the series.
     */
    fun authorOfTop(fits: List<Int>, titles: List<Pair<Int, String?>>): String? =
        if (fits.any { it >= 2 }) null else titles.filter { (score, author) -> score >= 3 && !author.isNullOrBlank() }.maxByOrNull { it.first }?.second?.trim()

    /** The authors with that one put first, once. */
    fun withAuthorOfTop(authors: List<TopEntry<Author>>, name: String?, make: (String) -> Author): List<TopEntry<Author>> {
        if (name == null) return authors
        val known = authors.find { AuthorSearch.key(it.item.name) == AuthorSearch.key(name) }
        return listOf(TopEntry(known?.item ?: make(name), 2, known?.own == true)) + (authors - setOfNotNull(known))
    }
}
