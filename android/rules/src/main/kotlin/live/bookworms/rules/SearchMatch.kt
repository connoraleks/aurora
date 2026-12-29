package live.bookworms.rules

import java.text.Normalizer

/** The app's own pages that Search can take you to. The rest of the iPhone's join as they're built. */
enum class SearchPlace(val id: String, val title: String, val words: String) {
    Import("import", "Import from Goodreads and more", "import goodreads storygraph hardcover audible csv"),
    Discover("discover", "Discover", "suggestions recommendations"),
    Awards("awards", "Book awards", "prize winners nominees pulitzer booker hugo nebula edgar newbery national"),
}

/**
 * The half of Search that never asks a catalog (src/domain/search.ts). A thing matches when every
 * word you typed starts a word of its title, author, series or name. Accents and punctuation don't count.
 */
object SearchMatch {
    /** The catalogs turn one letter away. */
    const val MIN_QUERY = 2

    /** Authors and comics beyond your library wait for a third letter. */
    const val MIN_LOOKUP = 3
    private const val LONGEST = 100

    /** What a thing is found by. */
    data class Item(val title: String, val authors: List<String> = emptyList(), val series: String? = null)

    private val ACCENTS = Regex("""[\u0300-\u036f]""")
    private val APOSTROPHES = Regex("""['’]""")
    private val NOT_A_LETTER = Regex("""[^\p{L}\p{N}]+""")
    private val SPACES = Regex("""\s+""")

    /** "Don't Panic!" is "dont" and "panic". */
    fun words(text: String): List<String> = Normalizer.normalize(text, Normalizer.Form.NFD)
        .replace(ACCENTS, "").lowercase().replace(APOSTROPHES, "").split(NOT_A_LETTER).filter { it.isNotEmpty() }

    /**
     * 4 is exactly the title, 3 its start, 2 when every word starts a word of the title, 1 when
     * every word starts a word somewhere, 0 when it doesn't fit.
     */
    fun score(query: String, title: String, others: List<String?> = emptyList()): Int {
        val asked = words(query)
        if (asked.isEmpty()) return 0
        val inTitle = words(title)
        val whole = inTitle.joinToString(" ")
        val typed = asked.joinToString(" ")
        fun fits(words: List<String>) = asked.all { part -> words.any { it.startsWith(part) } }
        return when {
            whole == typed -> 4
            whole.startsWith(typed) -> 3
            fits(inTitle) -> 2
            fits(inTitle + others.flatMap { words(it.orEmpty()) }) -> 1
            else -> 0
        }
    }

    /** The best matches first. Ties keep the order they came in. */
    fun <T> best(items: List<T>, limit: Int, score: (T) -> Int): List<T> =
        items.map { it to score(it) }.filter { it.second > 0 }.sortedByDescending { it.second }.take(limit).map { it.first }

    /** Your own books that fit what you typed. */
    fun <T> library(query: String, books: List<T>, limit: Int = 20, item: (T) -> Item): List<T> =
        best(books, limit) { book -> item(book).let { score(query, it.title, it.authors + it.series) } }

    fun places(query: String, limit: Int = 3): List<SearchPlace> =
        if (query.trim().length < MIN_QUERY) emptyList() else best(SearchPlace.entries, limit) { score(query, it.title, listOf(it.words)) }

    /** One book, however two lists spell it: its title and first author as plain words. */
    fun bookKey(title: String, author: String?): String = "${words(title).joinToString(" ")}|${words(author.orEmpty()).joinToString(" ")}"

    /** The catalogs' answer without the books of yours already listed above it. */
    fun withoutShown(results: List<FoundBook>, shown: Set<String>): List<FoundBook> =
        results.filterNot { it.shelf != null && bookKey(it.title, it.authors.firstOrNull()) in shown }

    /** Recent searches, the newest first, each once. */
    fun remember(recent: List<String>, query: String, keep: Int = 8): List<String> {
        val typed = query.trim().replace(SPACES, " ").take(LONGEST)
        if (typed.length < MIN_QUERY) return recent
        return (listOf(typed) + recent.filter { it.lowercase() != typed.lowercase() }).take(keep)
    }

    /** Where a found book sits. Null for a status only a newer version knows. */
    fun statusLabel(status: String): String? = Bookcase.title(status).takeIf { it != status }
}
