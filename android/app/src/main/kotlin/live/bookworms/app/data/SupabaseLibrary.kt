package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import java.time.ZoneId
import kotlin.time.Duration.Companion.seconds
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.Keepsakes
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

    override suspend fun spineColors(reader: String?): SpineAnswer = door.asked {
        val answer = json.decodeFromJsonElement<SpineColors>(website.post("spine-colors", buildJsonObject { reader?.let { put("user", it) } }))
        SpineAnswer(answer.palettes.mapNotNull { (cover, colors) -> Spines.checked(colors.base, colors.accent, colors.ink)?.let { cover to it } }.toMap(), answer.pending)
    }

    // How your bookcase is built

    override suspend fun bookcase(): Bookcase = door.signedIn { me ->
        coroutineScope {
            val stamps = async {
                counted()
                door.rows(client.from("user_achievements").select(Columns.raw("key")) { filter { eq("user_id", me) } }.data).mapNotNull { (it as? JsonObject)?.text("key") }
            }
            val row = settings(me, Reads.SHELF_LOOK_COLUMNS)
            val look = ShelfLook.of(row?.text("bookcase_shelf"), row?.text("bookcase_back"), row?.text("bookcase_edge"), row?.get(KEEPSAKES), row?.get(SPOTS))
            val earned = Keepsakes.earned(stamps.await())
            Bookcase(look.copy(keepsakes = look.keepsakes.filter { it in earned }), earned)
        }
    }

    /** A stamp is only there once somebody has asked for it to be counted. Without an answer you have those from before. */
    private suspend fun counted() {
        try {
            withTimeoutOrNull(4.seconds) { door.asked { door.call("sync_achievements", "p_tz" to JsonPrimitive(ZoneId.systemDefault().id)) } }
        } catch (_: BackendError) {
        }
    }

    override suspend fun saveShelfStyle(style: ShelfStyle) = door.signedIn { me -> built(me, "bookcase_shelf" to JsonPrimitive(style.key)) }

    override suspend fun saveShelfLook(look: ShelfLook, before: List<Keepsake>?) = door.signedIn { me ->
        val how = listOf("bookcase_shelf" to JsonPrimitive(look.style.key), "bookcase_back" to JsonPrimitive(look.back.key), "bookcase_edge" to JsonPrimitive(look.edge.key))
        val out = before?.let { Keepsakes.merged(keys(me).mapNotNull { (it as? JsonPrimitive)?.takeIf { it.isString }?.content }, it, look.keepsakes) }
        built(me, *(how + listOfNotNull(out?.let { KEEPSAKES to texts(it) })).toTypedArray())
        out?.mapNotNull(Keepsake::of)
    }

    // What a newer version set out or moved is written back as it was.

    override suspend fun moveKeepsake(keepsake: Keepsake, spot: KeepsakeSpot?) = door.signedIn { me ->
        val now = (settings(me, SPOTS)?.get(SPOTS) as? JsonObject).orEmpty()
        built(me, SPOTS to JsonObject(if (spot == null) now - keepsake.key else now + Keepsakes.json(mapOf(keepsake to spot))))
    }

    override suspend fun putAway(keepsake: Keepsake) = door.signedIn { me ->
        val now = keys(me)
        val left = now - JsonPrimitive(keepsake.key)
        if (left.size < now.size) built(me, KEEPSAKES to JsonArray(left))
    }

    private suspend fun keys(me: String) = (settings(me, KEEPSAKES)?.get(KEEPSAKES) as? JsonArray).orEmpty()

    private suspend fun settings(me: String, columns: String) = door.rows(client.from("user_settings").select(Columns.raw(columns)) { filter { eq("user_id", me) } }.data).firstOrNull() as? JsonObject

    private fun JsonObject.text(column: String) = (get(column) as? JsonPrimitive)?.takeIf { it.isString }?.content

    private suspend fun built(me: String, vararg how: Pair<String, JsonElement>) {
        client.from("user_settings").upsert(JsonObject(how.toMap() + ("user_id" to JsonPrimitive(me)))) { onConflict = "user_id" }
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
        const val KEEPSAKES = "bookcase_keepsakes"
        const val SPOTS = "bookcase_keepsake_spots"
        /** The database moves a book at a time, and 500 at most. */
        const val MOVED_AT_ONCE = 100

        /** Ids go in the question's address, which has room for so many. */
        const val IN_AN_ADDRESS = 200
    }
}
