package live.bookworms.rules

import kotlinx.serialization.Serializable

/** A book as a catalog knows it (BookCandidate in src/domain/book-search.ts, AuthorBook on an author's page). */
@Serializable
data class FoundBook(
    val title: String,
    val subtitle: String? = null,
    val authors: List<String> = emptyList(),
    val coverUrl: String? = null,
    val publishedYear: Int? = null,
    val pageCount: Int? = null,
    val isbn13: String? = null,
    val openLibraryId: String? = null,
    val googleBooksId: String? = null,
    /** Where you have it, when it's in your library. */
    val shelf: String? = null,
    /** How many people you can see have it. */
    val knownReaders: Int = 0,
    /** Book Worms' own id, when an author's page knows it. */
    val bookId: String? = null,
    val seriesName: String? = null,
    val seriesPosition: Double? = null,
) {
    /** What a search says about a book somebody has already: you, or people you know. */
    val knownLabel: String?
        get() = when {
            shelf != null -> "In your Library"
            knownReaders == 1 -> "1 person you know has this"
            knownReaders > 1 -> "$knownReaders people you know have this"
            else -> null
        }
}
