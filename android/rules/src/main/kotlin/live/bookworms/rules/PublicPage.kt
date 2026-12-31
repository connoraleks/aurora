package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/** The books anybody may see on somebody's page, when their library isn't shared with you (src/domain/public-page.ts). */
@Serializable
data class PublicPage(
    val name: String,
    val topBooks: List<SpaceBook> = emptyList(),
    val reading: List<Reading> = emptyList(),
    val finished: List<Finished> = emptyList(),
    /** [finished] are the best rated then, not the latest. */
    val datesHidden: Boolean = false,
) {
    @Serializable
    data class Reading(val book: SpaceBook, val percent: Int)

    /** The [rating] is in half stars, 1 to 10. */
    @Serializable
    data class Finished(val book: SpaceBook, val rating: Int?)

    val finishedHeading: String get() = if (datesHidden) "Books they rated highest" else "Latest books"
    val isEmpty: Boolean get() = topBooks.isEmpty() && reading.isEmpty() && finished.isEmpty()

    companion object {
        /** From what public_page() answers. Null when the page is closed. */
        fun of(stored: JsonElement?): PublicPage? {
            val page = stored.parts ?: return null
            page["username"].text ?: return null
            fun <T> books(key: String, read: (SpaceBook, JsonElement?) -> T): List<T> = page[key].items.mapNotNull { row -> SpaceBook.of(row)?.let { read(it, row) } }
            return PublicPage(
                name = page["name"].text ?: return null,
                topBooks = SpaceBook.all(page["top_books"]),
                reading = books("reading") { book, row -> Reading(book, row.parts?.get("percent").count.coerceAtMost(100)) },
                finished = books("finished") { book, row -> Finished(book, row.parts?.get("rating").count.takeIf { it > 0 }) },
                datesHidden = page["dates_hidden"].yes,
            )
        }
    }
}
