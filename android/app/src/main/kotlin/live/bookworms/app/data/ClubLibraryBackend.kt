package live.bookworms.app.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.SpaceBook

/** A free book in a club's library. [addedBy] is null once who added it has no account anymore. */
data class LibraryBook(val book: SpaceBook, val year: Int?, val ebookId: String?, val audiobookId: String?, val addedBy: String?, val addedAt: String) {
    val editions: ClubLibrary.Editions get() = ClubLibrary.Editions(ebookId != null, audiobookId != null)
}

/** A free book as the website finds it. [bookId] is the catalog's, when it's in there already, else [candidate] is what to send back to add it. */
@Serializable
data class FreeBook(
    val bookId: String? = null,
    val title: String,
    val authors: List<String> = emptyList(),
    val coverUrl: String? = null,
    val publishedYear: Int? = null,
    val ebook: Boolean = false,
    val audiobook: Boolean = false,
    val inLibrary: Boolean = false,
    val candidate: JsonObject? = null,
) {
    val key: String get() = bookId ?: "$title|${authors.firstOrNull().orEmpty()}|${publishedYear ?: 0}"
    val editions: ClubLibrary.Editions get() = ClubLibrary.Editions(ebook, audiobook)
}

/** The free books a club keeps for everyone in it. Who may see them and take one off, the database decides. */
interface ClubLibraryBackend {
    /** The newest first. */
    suspend fun clubLibrary(clubId: String): List<LibraryBook>

    suspend fun libraryCount(clubId: String): Int

    /** These people's copies of these books, as far as each of them lets you see. */
    suspend fun libraryCopies(bookIds: Collection<String>, userIds: Collection<String>): List<ClubLibrary.Copy>

    /** What matches [words]; with fewer than two letters, classics this club doesn't have yet. */
    suspend fun freeBooks(clubId: String, words: String): List<FreeBook>

    /** One that's there already is fine. A refusal has words for the reader. */
    suspend fun addToLibrary(clubId: String, book: FreeBook)

    suspend fun removeFromLibrary(clubId: String, bookId: String)
}
