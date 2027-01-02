package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.Reads

/** The shelves you make yourself, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseShelves(private val door: SupabaseDoor) : ShelvesBackend {
    private val client = door.client

    @Serializable
    private data class Id(val id: String)

    @Serializable
    private data class Copy(@SerialName("user_book_id") val shelfId: String)

    override suspend fun shelves(): List<MyShelf> = door.signedIn { me -> door.shelvesOf(me) }

    override suspend fun addShelf(name: String): String = door.signedIn {
        val answer = client.from("collections").insert(buildJsonObject { put("name", name) }) { select(Columns.raw("id")) }
        door.readable<Id>(door.rows(answer.data)).first().id
    }

    override suspend fun changeShelf(id: String, name: String, description: String?) = change(id) {
        put("name", name)
        put("description", description)
    }

    override suspend fun changeAudience(id: String, key: String) = change(id) { put("visibility", key) }

    override suspend fun numberShelf(id: String, on: Boolean) = change(id) { put("numbered", on) }

    private suspend fun change(id: String, to: JsonObjectBuilder.() -> Unit) = door.signedIn {
        val changed = client.from("collections").update(buildJsonObject(to)) {
            filter { eq("id", id) }
            select(Columns.raw("id"))
        }
        if (door.rows(changed.data).isEmpty()) throw gone()
    }

    override suspend fun removeShelf(id: String) = door.signedIn {
        client.from("collections").delete { filter { eq("id", id) } }
        Unit
    }

    override suspend fun putOnShelf(id: String, shelfIds: List<String>): List<String> = put(shelfIds.map { shelfId ->
        buildJsonObject {
            put("collection_id", id)
            put("user_book_id", shelfId)
        }
    })

    override suspend fun putBackOnShelf(id: String, places: List<ShelfPlace>): List<String> = put(places.map { place ->
        buildJsonObject {
            put("collection_id", id)
            put("user_book_id", place.shelfId)
            put("note", place.note)
            put("suggested_by", place.suggestedBy)
            put("position", place.position)
            put("added_at", place.addedAt)
        }
    })

    private suspend fun put(rows: List<JsonObject>): List<String> {
        if (rows.isEmpty()) return emptyList()
        return door.signedIn {
            val added = try {
                client.from("collection_books").upsert(rows) {
                    onConflict = "collection_id,user_book_id"
                    ignoreDuplicates = true
                    select(Columns.raw("user_book_id"))
                }
            } catch (e: PostgrestRestException) {
                // Nothing to hang them on, or nothing of yours.
                throw if (e.code == "23503" || e.code == "42501") gone() else e
            }
            door.readable<Copy>(door.rows(added.data)).map { it.shelfId }
        }
    }

    override suspend fun takeOffShelf(id: String, shelfIds: List<String>): List<ShelfPlace> = door.signedIn {
        shelfIds.chunked(IN_AN_ADDRESS).flatMap { part ->
            val took = client.from("collection_books").delete {
                filter {
                    eq("collection_id", id)
                    isIn("user_book_id", part)
                }
                select(Columns.raw("user_book_id,note,suggested_by,position,added_at"))
            }
            door.readable<ShelfPlace>(door.rows(took.data))
        }
    }

    override suspend fun orderShelves(ids: List<String>) = door.signedIn {
        door.call("reorder_collections", "p_ids" to JsonArray(ids.map(::JsonPrimitive)))
        Unit
    }

    override suspend fun orderBooks(id: String, shelfIds: List<String>) = door.signedIn {
        door.call("reorder_collection_books", "p_collection" to JsonPrimitive(id), "p_entries" to JsonArray(shelfIds.map(::JsonPrimitive)))
        Unit
    }

    private fun gone() = BackendError(404, BackendError.GONE, "No such shelf")

    private companion object {
        /** Ids go in the question's address, which has room for so many. */
        const val IN_AN_ADDRESS = 200
    }
}

@Serializable
private data class ShelfWithBooks(val id: String, val name: String, val description: String? = null, val books: List<On> = emptyList(), val visibility: String = "library", val numbered: Boolean = false) {
    @Serializable
    data class On(@SerialName("user_book_id") val shelfId: String, @SerialName("added_at") val addedAt: String, val position: Int = 0)

    /** One you never placed stands before those you did, the last added first. */
    fun shelf() = MyShelf(id, name, description, books.sortedWith(compareBy<On> { it.position }.thenByDescending { it.addedAt }).map { it.shelfId }, visibility, numbered)
}

/** The shelves you made, in your order, or those of somebody else that they let you see. */
internal suspend fun SupabaseDoor.shelvesOf(userId: String): List<MyShelf> {
    val answer = client.from("collections").select(Columns.raw("${Reads.COLLECTION_COLUMNS}, visibility, numbered")) {
        filter { eq("user_id", userId) }
        order("position", Order.ASCENDING)
        order("created_at", Order.ASCENDING)
    }
    return readable<ShelfWithBooks>(rows(answer.data)).map { it.shelf() }
}
