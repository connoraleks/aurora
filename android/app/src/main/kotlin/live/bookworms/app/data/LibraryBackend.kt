package live.bookworms.app.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.MissingBook
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpinePalette

/** A book that moved with others, and how it stood before. */
@Serializable
data class MovedBook(val id: String, val point: JsonElement)

/** What moved, and what stopped the rest when it isn't everything. */
data class Moves(val done: List<MovedBook>, val failed: BackendError? = null)

/** How many books were looked up just now, and how many never were. */
@Serializable
data class GenreFill(val checked: Int, val remaining: Int)

/** Colors by cover address, and how many covers are still to be read. */
data class SpineAnswer(val palettes: Map<String, SpinePalette>, val pending: Int)

/** Everything the app asks and saves about your library as a whole, by the rules of [BookBackend]. */
interface LibraryBackend {
    /** Your tags on each of your copies. */
    suspend fun tags(): Map<String, List<String>>

    /** Twice is the same as once. */
    suspend fun addTag(shelfId: String, tag: String)
    suspend fun removeTag(shelfId: String, tag: String)

    /** The catalog's books of these series, yours among them, by the series' key. */
    suspend fun booksOfSeries(seriesIds: List<String>): Map<String, List<MissingBook>>

    /** Has the website look up the genres of a few of your books it never asked about. */
    suspend fun findGenres(): GenreFill

    /** The colors of your books' covers. The website reads a couple of dozen new ones each time. */
    suspend fun spineColors(reader: String? = null): SpineAnswer

    /** How your bookcase is built. It's the one everybody starts with until you choose. */
    suspend fun bookcase(): Bookcase

    /** Stands your books on other boards. The rest of your look and your keepsakes stay as they are. */
    suspend fun saveShelfStyle(style: ShelfStyle)

    /**
     * Which keepsakes are out stays as it is unless you changed them from [before], and where they stand
     * always does. Answers with those that are out now, because others may have been set out meanwhile.
     */
    suspend fun saveShelfLook(look: ShelfLook, before: List<Keepsake>?): List<Keepsake>?

    /** Stands a keepsake somewhere else, or lets it find its own shelf again. The others stay where they are. */
    suspend fun moveKeepsake(keepsake: Keepsake, spot: KeepsakeSpot?)

    /** The others stay out. */
    suspend fun putAway(keepsake: Keepsake)

    /** Read is read before, on a day you don't remember. Fails when nothing moved at all. */
    suspend fun moveBooks(shelfIds: List<String>, status: String): Moves
    suspend fun undoMoves(moves: List<MovedBook>)
    suspend fun setFormat(shelfIds: List<String>, format: String?)
    suspend fun removeCopies(shelfIds: List<String>)

    /** Your own order of a section's books, all of them. One brought to the front of Reading now is Home's main book from then on. */
    suspend fun orderLibrary(shelfIds: List<String>)

    /** The same for the one shelf with all you've read, which has an order of its own beside that of the years. */
    suspend fun orderRead(shelfIds: List<String>)

    /** Your library as a CSV that Goodreads, StoryGraph and Hardcover can import. */
    suspend fun goodreadsFile(): ByteArray
}

/** How your bookcase is built, with only the keepsakes whose stamp you have, and all that are [earned]. */
data class Bookcase(val look: ShelfLook, val earned: List<Keepsake>)
