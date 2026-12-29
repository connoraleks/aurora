package live.bookworms.rules

import kotlinx.serialization.Serializable

/** An author as the catalog knows them, and how many of their books you have. */
@Serializable
data class Author(
    val name: String,
    /** Open Library's id, "OL23919A". */
    val openLibraryKey: String? = null,
    /** "1947–" or "1835–1910". */
    val years: String? = null,
    /** The book they're best known for. */
    val topWork: String? = null,
    /** May have no picture behind it: initials show then. */
    val photoUrl: String? = null,
    /** How many of the catalog's readers have their books: tells a known author from a namesake. */
    val reads: Int? = null,
    val libraryCount: Int = 0,
)

/** Authors in Search (src/domain/author-search.ts). Names that read the same are one author. */
object AuthorSearch {
    private val OPEN_LIBRARY = Regex("""OL\d+A""")

    /** "J.R.R. Tolkien" and "j r r tolkien" are one author. */
    fun key(name: String): String = SearchMatch.words(name).joinToString(" ")

    fun isOpenLibraryKey(key: String?): Boolean = key != null && OPEN_LIBRARY.matches(key)

    /** As the rest of Search, and initials typed together: "jk rowling" finds J. K. Rowling. */
    fun match(query: String, name: String): Int {
        val score = SearchMatch.score(query, name)
        if (score > 0) return score
        val typed = SearchMatch.words(query).joinToString("")
        return if (typed.length >= 2 && SearchMatch.words(name).joinToString("").startsWith(typed)) 1 else 0
    }

    /** The first authors of your own books that fit, the best fit first, then whoever you have more of. */
    fun <T> inLibrary(query: String, books: List<T>, limit: Int = 12, authors: (T) -> List<String>): List<Author> = books
        .mapNotNull { authors(it).firstOrNull()?.trim()?.ifEmpty { null } }
        .groupBy(::key).values
        .map { names -> Author(names.first(), libraryCount = names.size) to match(query, names.first()) }
        .filter { it.second > 0 }
        .sortedWith(compareByDescending<Pair<Author, Int>> { it.second }.thenByDescending { it.first.libraryCount })
        .take(limit).map { it.first }

    /** Yours first, with what the catalog knows of them, then the catalog's that aren't there yet. */
    fun merge(mine: List<Author>, catalog: List<Author>, limit: Int): List<Author> {
        val known = catalog.associateBy { key(it.name) }
        val listed = mine.map { key(it.name) }.toSet()
        return (mine.map { author -> known[key(author.name)]?.copy(name = author.name, libraryCount = author.libraryCount) ?: author } +
            catalog.filter { key(it.name) !in listed }.map { it.copy(libraryCount = 0) }).take(limit)
    }

    /** "1947– · 3 books in your library", "1835–1910 · Wrote Tom Sawyer". */
    fun line(author: Author): String = listOfNotNull(
        author.years?.ifEmpty { null },
        when {
            author.libraryCount > 0 -> "${author.libraryCount} ${if (author.libraryCount == 1) "book" else "books"} in your library"
            else -> author.topWork?.ifEmpty { null }?.let { "Wrote $it" }
        },
    ).joinToString(" · ")

    /** Your books by an author, who needn't be the first named. */
    fun <T> byAuthor(books: List<T>, name: String, authors: (T) -> List<String>): List<T> {
        val key = key(name)
        return if (key.isEmpty()) emptyList() else books.filter { book -> authors(book).any { key(it) == key } }
    }
}
