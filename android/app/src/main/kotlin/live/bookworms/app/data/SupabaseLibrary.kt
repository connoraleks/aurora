package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Reads
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.Spines

/** Your library as a whole, at the database and at the website: the same questions and changes as the iPhone app's. */
internal class SupabaseLibrary(private val door: SupabaseDoor, private val website: Website) : LibraryBackend {
    private val client = door.client
    private val json = door.json

    // Tags

    override suspend fun tags(): Map<String, List<String>> = door.signedIn { json.decodeFromString(door.call("my_book_tags")) }

    override suspend fun addTag(shelfId: String, tag: String) = door.signedIn {
        try {
            client.from("book_tags").insert(buildJsonObject {
                put("user_book_id", shelfId)
                put("tag", tag)
            })
        } catch (e: PostgrestRestException) {
            // It's on the book already.
            if (e.code != "23505") throw e
        }
        Unit
    }

    override suspend fun removeTag(shelfId: String, tag: String) = door.signedIn {
        client.from("book_tags").delete {
            filter {
                eq("user_book_id", shelfId)
                eq("tag", tag)
            }
        }
        Unit
    }

    // Series and genres

    @Serializable
    private data class SeriesRow(
        val id: String,
        val title: String,
        @SerialName("cover_url") val coverUrl: String? = null,
        @SerialName("series_name") val series: String? = null,
        @SerialName("series_position") val position: Double? = null,
    )

    override suspend fun booksOfSeries(seriesIds: List<String>): Map<String, List<MissingBook>> = door.signedIn {
        if (seriesIds.isEmpty()) return@signedIn emptyMap()
        val answer = client.from("books").select(Columns.raw(Reads.SERIES_BOOK_COLUMNS)) {
            filter { isIn("hardcover_series_id", seriesIds.take(IN_AN_ADDRESS)) }
            order("series_position", Order.ASCENDING, nullsFirst = false)
            limit(1000)
        }
        door.readable<SeriesRow>(door.rows(answer.data)).filter { it.series != null }
            .groupBy({ Series.key(it.series!!) }) { MissingBook(it.id, it.title, it.coverUrl, it.position) }
    }

    override suspend fun findGenres(): GenreFill = door.asked { json.decodeFromJsonElement(website.post("me/library/genres", JsonObject(emptyMap()))) }

    @Serializable
    private data class Colors(val base: String? = null, val accent: String? = null, val ink: String? = null)

    @Serializable
    private data class SpineColors(val palettes: Map<String, Colors>, val pending: Int = 0)

    override suspend fun spineColors(): SpineAnswer = door.asked {
        val answer = json.decodeFromJsonElement<SpineColors>(website.post("spine-colors", JsonObject(emptyMap())))
        SpineAnswer(answer.palettes.mapNotNull { (cover, colors) -> Spines.checked(colors.base, colors.accent, colors.ink)?.let { cover to it } }.toMap(), answer.pending)
    }

    // How your bookcase is built

    override suspend fun shelfLook(): ShelfLook = door.signedIn { me ->
        val row = door.rows(client.from("user_settings").select(Columns.raw(Reads.SHELF_LOOK_COLUMNS)) { filter { eq("user_id", me) } }.data).firstOrNull() as? JsonObject
        fun kept(column: String) = (row?.get(column) as? JsonPrimitive)?.takeIf { it.isString }?.content
        ShelfLook.of(kept("bookcase_shelf"), kept("bookcase_back"), kept("bookcase_edge"))
    }

    override suspend fun saveShelfStyle(style: ShelfStyle) = built("bookcase_shelf" to style.key)
    override suspend fun saveShelfLook(look: ShelfLook) = built("bookcase_shelf" to look.style.key, "bookcase_back" to look.back.key, "bookcase_edge" to look.edge.key)

    private suspend fun built(vararg how: Pair<String, String>) = door.signedIn { me ->
        client.from("user_settings").upsert(JsonObject((how.toList() + ("user_id" to me)).associate { (column, value) -> column to JsonPrimitive(value) })) { onConflict = "user_id" }
        Unit
    }

    // Several books

    override suspend fun moveBooks(shelfIds: List<String>, status: String): Moves {
        val done = mutableListOf<MovedBook>()
        for (part in shelfIds.chunked(MOVED_AT_ONCE)) {
            try {
                done += door.signedIn {
                    json.decodeFromString<List<MovedBook>>(door.call("move_books", "p_user_books" to texts(part), "p_status" to JsonPrimitive(status)))
                }
            } catch (e: BackendError) {
                if (done.isEmpty()) throw e
                return Moves(done, e)
            }
        }
        if (done.isEmpty() && shelfIds.isNotEmpty()) throw BackendError(404, BackendError.GONE, "None of these copies is there")
        return Moves(done)
    }

    override suspend fun undoMoves(moves: List<MovedBook>) = door.signedIn {
        // The last moved goes back first, so that each finds the shelf as it left it.
        for (part in moves.chunked(MOVED_AT_ONCE).reversed()) door.call("undo_move_books", "p_moves" to json.encodeToJsonElement(part))
    }

    override suspend fun setFormat(shelfIds: List<String>, format: String?) = door.signedIn {
        for (part in shelfIds.chunked(IN_AN_ADDRESS)) client.from("user_books").update(buildJsonObject { put("format", format) }) { filter { isIn("id", part) } }
    }

    override suspend fun removeCopies(shelfIds: List<String>) = door.signedIn {
        for (part in shelfIds.chunked(IN_AN_ADDRESS)) client.from("user_books").delete { filter { isIn("id", part) } }
    }

    override suspend fun orderLibrary(shelfIds: List<String>) = order("reorder_library", shelfIds)
    override suspend fun orderRead(shelfIds: List<String>) = order("reorder_read_shelf", shelfIds)

    private suspend fun order(how: String, shelfIds: List<String>) = door.signedIn {
        door.call(how, "p_entries" to texts(shelfIds))
        Unit
    }

    private fun texts(all: List<String>) = JsonArray(all.map(::JsonPrimitive))

    // As a file

    override suspend fun goodreadsFile(): ByteArray = door.asked { website.file("me/export/goodreads") }

    private companion object {
        /** The database moves a book at a time, and 500 at most. */
        const val MOVED_AT_ONCE = 100

        /** Ids go in the question's address, which has room for so many. */
        const val IN_AN_ADDRESS = 200
    }
}
