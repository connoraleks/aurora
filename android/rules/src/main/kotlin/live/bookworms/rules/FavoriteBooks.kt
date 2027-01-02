package live.bookworms.rules

/** A copy on somebody's shelf, with the book it's of. */
data class Shelved(val copy: ShelfBook, val bookId: String, val coverUrl: String?) {
    internal val book get() = SpaceBook(bookId, copy.about.title, copy.about.authors, coverUrl)
}

/** The books behind somebody's favorites and behind their name (src/domain/favorite-books.ts). Only from the shelf you may see. */
class FavoriteBooks private constructor(
    val authors: List<Stack>,
    val series: List<Stack>,
    /** Favorites with no book on the shelf. */
    val otherAuthors: List<String>,
    val otherSeries: List<String>,
    /** The covers behind the name. None when they don't fill a row. */
    val banner: List<SpaceBook>,
) {
    /** The first books of a favorite, and how many there are. A series has its shelf's [key]. */
    class Stack(val name: String, val books: List<SpaceBook>, val detail: String, val key: String? = null)

    companion object {
        /** How many covers a stack shows. */
        const val STACK = 4
        private const val BANNER_MOST = 14
        private const val BANNER_LEAST = 5
        private val STATUSES = listOf("finished", "reading", "want_to_read")

        /** With a cover before without, read before not, then the stars, the latest touched and the title. */
        private val byShowing = compareBy<Shelved> { it.coverUrl == null }
            .thenBy { shelved -> STATUSES.indexOf(shelved.copy.status).let { if (it < 0) STATUSES.size else it } }
            .thenByDescending { it.copy.rating ?: 0 }
            .thenByDescending { it.copy.updatedAt }
            .thenBy { it.copy.about.title }

        fun of(topBooks: List<SpaceBook>, favorites: Favorites, shelf: List<Shelved>): FavoriteBooks {
            val byAuthor = favorites.authors.map { it to written(shelf, it) }
            val shelves = if (favorites.series.isEmpty()) emptyList() else SeriesShelves.of(shelf.map { it.copy }, emptyMap()).first
            val bySeries = favorites.series.map { name -> name to Series.key(name).takeIf { it.isNotEmpty() }?.let { key -> shelves.firstOrNull { key in it.keys } } }
            val copies = shelf.associateBy { it.copy.id }
            fun SeriesShelves.Shelf.shelved() = books.mapNotNull { copies[it.id] }
            return FavoriteBooks(
                authors = byAuthor.filter { it.second.isNotEmpty() }.map { (name, books) -> Stack(name, books.shown(), detail(books)) },
                series = bySeries.mapNotNull { (name, found) -> found?.let { Stack(name, it.shelved().shown(), "${it.books.size} in library", it.note.key) } },
                otherAuthors = byAuthor.filter { it.second.isEmpty() }.map { it.first },
                otherSeries = bySeries.filter { it.second == null }.map { it.first },
                banner = banner(topBooks, byAuthor.map { it.second } + bySeries.map { it.second?.shelved().orEmpty() }, shelf),
            )
        }

        private fun written(shelf: List<Shelved>, name: String): List<Shelved> {
            val key = AuthorSearch.key(name).ifEmpty { return emptyList() }
            return shelf.filter { shelved -> shelved.copy.about.authors.any { AuthorSearch.key(it) == key } }.sortedWith(byShowing)
        }

        private fun List<Shelved>.shown() = take(STACK).map { it.book }

        private fun detail(books: List<Shelved>): String {
            val read = books.count { it.copy.status == "finished" }
            return if (read > 0) "$read read" else Words.counted(books.size, "book")
        }

        /** The Top 8, then the favorites taking turns, then the best of what's read. */
        private fun banner(topBooks: List<SpaceBook>, favorites: List<List<Shelved>>, shelf: List<Shelved>): List<SpaceBook> {
            val turns = (0 until (favorites.maxOfOrNull { it.size } ?: 0)).flatMap { turn -> favorites.mapNotNull { it.getOrNull(turn) } }
            val read = shelf.filter { it.copy.status == "finished" }.sortedWith(byShowing)
            val picked = (topBooks + (turns + read).map { it.book }).filter { it.coverUrl != null }.distinctBy { it.id }
            return row(picked)
        }

        /** As many covers as run across the top of a page. None when there are too few to fill it. */
        internal fun row(books: List<SpaceBook>): List<SpaceBook> = if (books.size < BANNER_LEAST) emptyList() else books.take(BANNER_MOST)
    }
}
