package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import java.time.Instant
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SharedShelf
import live.bookworms.rules.SharedShelves

/** Shelves friends share, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseSharedShelves(private val door: SupabaseDoor) : SharedShelvesBackend {
    private val client = door.client

    override suspend fun sharedShelf(id: String): SharedShelf? = door.signedIn {
        val row = door.json.parseToJsonElement(door.call("shelf_page", "p_shelf" to JsonPrimitive(id)).ifBlank { "null" })
        if (row is JsonNull) null else SharedShelf.of(row) ?: throw door.unreadable("shelf", "The shelf couldn't be read")
    }

    override suspend fun shelfFeed(userIds: List<String>): List<SharedShelf> {
        if (userIds.isEmpty()) return emptyList()
        return door.signedIn {
            val rows = door.rows(door.call("shelf_feed", "p_users" to JsonArray(userIds.map(::JsonPrimitive)), "p_days" to JsonPrimitive(FEED_DAYS), "p_limit" to JsonPrimitive(SHELVES)))
            SharedShelf.all(rows).also { if (it.isEmpty() && rows.isNotEmpty()) throw door.unreadable("rows", "No row could be read") }
        }
    }

    override suspend fun shareShelf(id: String) = door.signedIn {
        val shared = refusing(SharedShelves::shareError) {
            client.from("collections").update(buildJsonObject { put("shared_at", Instant.now().toString()) }) {
                filter { eq("id", id) }
                select(Columns.raw("id"))
            }
        }
        if (door.rows(shared.data).isEmpty()) throw gone()
    }

    override suspend fun noteOnShelf(id: String, copyId: String, note: String?) = door.signedIn {
        val noted = client.from("collection_books").update(buildJsonObject { put("note", note) }) {
            filter {
                eq("collection_id", id)
                eq("user_book_id", copyId)
            }
            select(Columns.raw("user_book_id"))
        }
        if (door.rows(noted.data).isEmpty()) throw gone()
    }

    override suspend fun answerShelf(id: String, words: String) = door.signedIn {
        refusing(SharedShelves::replyError) {
            client.from("shelf_replies").insert(buildJsonObject {
                put("collection_id", id)
                put("body", words.trim())
            })
        }
        Unit
    }

    override suspend fun removeShelfReply(id: String) = remove("shelf_replies", id)

    override suspend fun suggestForShelf(id: String, bookId: String, note: String?) = door.signedIn {
        client.from("shelf_suggestions").insert(buildJsonObject {
            put("collection_id", id)
            put("book_id", bookId)
            put("note", note)
        })
        Unit
    }

    override suspend fun takeBackSuggestion(id: String) = remove("shelf_suggestions", id)

    /** What the database won't remove comes back as nothing removed. */
    private suspend fun remove(from: String, id: String) = door.signedIn {
        val removed = client.from(from).delete {
            filter { eq("id", id) }
            select(Columns.raw("id"))
        }
        if (door.rows(removed.data).isEmpty()) throw gone()
    }

    override suspend fun decideSuggestion(id: String, add: Boolean) = door.signedIn {
        try {
            door.call("decide_shelf_suggestion", "p_suggestion" to JsonPrimitive(id), "p_add" to JsonPrimitive(add))
        } catch (e: PostgrestRestException) {
            throw if (e.code == ClubCareBackend.NOT_YOURS) gone() else e
        }
        Unit
    }

    override suspend fun addShelfToList(id: String): Int = door.signedIn {
        answer(door.call("add_shelf_to_list", "p_shelf" to JsonPrimitive(id)))?.intOrNull ?: throw door.unreadable("Shelf", "Books were added without a count")
    }

    override suspend fun copyShelf(id: String): String = door.signedIn {
        val made = refusing(SharedShelves::copyError) { door.call("save_shelf_copy", "p_shelf" to JsonPrimitive(id)) }
        answer(made)?.contentOrNull ?: throw door.unreadable("Shelf", "A copy was made without an id")
    }

    private fun answer(said: String) = door.json.parseToJsonElement(said.ifBlank { "null" }) as? JsonPrimitive

    override suspend fun reportShelf(id: String, reason: ReportReason, details: String?) = door.report("shelf", id, reason, details)
    override suspend fun reportShelfReply(id: String, reason: ReportReason, details: String?) = door.report("shelf_reply", id, reason, details)

    /** What the database turns down is [said] to the reader. */
    private suspend fun <T> refusing(said: (String?) -> String, work: suspend () -> T): T = try {
        work()
    } catch (e: PostgrestRestException) {
        throw BackendError(e.statusCode, e.code.orEmpty(), "The shelf wasn't changed", forReader = said(e.error))
    }

    private fun gone() = BackendError(404, BackendError.GONE, "It isn't there, or isn't yours")

    private companion object {
        // The iPhone app's.
        const val FEED_DAYS = 14
        const val SHELVES = 20
    }
}
