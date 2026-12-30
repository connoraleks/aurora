package live.bookworms.rules

import java.text.Normalizer
import java.time.Instant

/** A copy in your library, as far as its shelf, its place there and a search depend on it. */
data class ShelfBook(
    val id: String,
    val status: String,
    val updatedAt: String,
    val finishedOn: String?,
    /** Its title and authors, and what's known of its series. */
    val about: SeriesSource = SeriesSource(""),
    /** In half stars, 1 to 10. */
    val rating: Int? = null,
    val percent: Double = 0.0,
    /** Your own place for it on its status' or year's shelf. 0 is not placed. */
    val libraryPlace: Int = 0,
    /** Your own place for it on the one Read shelf. */
    val readPlace: Int = 0,
    val comicKind: String? = null,
    /** The genre it stands under ([Genres.of]). */
    val genre: String? = null,
    /** The stack of yours it's in. */
    val stackId: String? = null,
    /** Your own place for it there. 0 is not placed. */
    val stackPlace: Int = 0,
)

/** Comics are single issues, collected editions, graphic novels and manga. */
enum class BookKind(val key: String, val label: String) { Books("books", "Books"), Comics("comics", "Comics") }

/** What stands under a book: your stars (1 to 10 halves), how far you are, or the author. */
sealed interface SecondLine {
    data class Stars(val rating: Int) : SecondLine
    data class Progress(val percent: Double) : SecondLine
    data class Text(val text: String) : SecondLine
}

/** How a library stands on its shelves (src/domain/bookcase.ts and shelf-label.ts). */
object Bookcase {
    private val shelves = listOf(
        "reading" to "Reading now",
        "finished" to "Read",
        "want_to_read" to "Want to read",
        "did_not_finish" to "Didn't finish",
    )

    /** What a status is called, everywhere it's named. */
    fun title(status: String): String = shelves.firstOrNull { it.first == status }?.second ?: status

    /** In the order you pick from them. */
    val statuses: List<String> = listOf("reading", "want_to_read", "finished", "did_not_finish")

    fun knows(status: String): Boolean = status in statuses

    private val ACCENTS = Regex("[\\u0300-\\u036f]")
    private val NOT_A_LETTER = Regex("""[^\p{L}\p{N}]+""")
    private const val MAX_FOLDED = 60

    private fun kind(book: ShelfBook) = if (book.comicKind == null) BookKind.Books else BookKind.Comics

    /** Without accents and punctuation, so that "bronte" finds "Brontë". */
    fun searchKey(text: String): String = Normalizer.normalize(text, Normalizer.Form.NFD).replace(ACCENTS, "").lowercase().replace(NOT_A_LETTER, " ").trim()

    /** The books with every typed word in their title, subtitle, authors or series, in the order they came. */
    fun matches(books: List<ShelfBook>, query: String, status: String?, kind: BookKind?): List<ShelfBook> {
        val words = searchKey(query).split(" ").filter { it.isNotEmpty() }
        return books.filter { book ->
            (status == null || book.status == status) && (kind == null || kind(book) == kind) && (words.isEmpty() || searched(book.about).let { text -> words.all { it in text } })
        }
    }

    private fun searched(about: SeriesSource): String =
        searchKey((listOf(about.title, about.subtitle) + about.authors + about.ownSeries.orEmpty().ifEmpty { about.bookSeries }).filterNot { it.isNullOrEmpty() }.joinToString(" "))

    /** Whether to ask for books or comics: there are both, or one is picked. */
    fun offersKind(books: List<ShelfBook>, picked: BookKind?): Boolean = picked != null || books.distinctBy(::kind).size > 1

    /** The folded shelves after folding or opening one, the last folded last. */
    fun toggleFold(folded: List<String>, key: String, fold: Boolean): List<String> = (if (fold) folded - key + key else folded - key).takeLast(MAX_FOLDED)

    /**
     * Home's order for the books you're reading: the one you were last in first, then the latest
     * change. The first is Home's main book.
     */
    fun <T> byRecentActivity(books: List<T>, lastActiveAt: (T) -> String?, updatedAt: (T) -> String): List<T> = books.sortedWith(
        compareByDescending<T> { lastActiveAt(it)?.let(Days::instant) ?: Instant.MIN }.thenByDescending { Days.instant(updatedAt(it)) },
    )

    fun secondLine(status: String, percent: Double, rating: Int?, author: String?): SecondLine = when {
        status == "reading" -> SecondLine.Progress(percent)
        rating != null -> SecondLine.Stars(rating)
        else -> SecondLine.Text(author.orEmpty())
    }
}
