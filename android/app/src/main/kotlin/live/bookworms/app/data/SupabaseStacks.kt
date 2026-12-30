package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import kotlin.time.Duration.Companion.seconds
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.put

/** Your stacks, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseStacks(private val door: SupabaseDoor, private val website: Website) : StacksBackend {
    private val client = door.client

    @Serializable
    private data class Named(val id: String, val name: String)

    @Serializable
    private data class Names(val names: Map<String, String>)

    override suspend fun stackNames(): Map<String, String> = door.signedIn { me ->
        val answer = client.from("book_stacks").select(Columns.raw("id, name")) { filter { eq("user_id", me) } }
        door.readable<Named>(door.rows(answer.data)).associate { it.id to it.name }
    }

    override suspend fun automaticStackNames(): Map<String, String> = door.asked { door.json.decodeFromJsonElement<Names>(website.get("stacks", within = 15.seconds)).names }

    override suspend fun stackBooks(shelfIds: List<String>, name: String?, into: String?): String = door.signedIn {
        val answer = try {
            door.call("stack_books", "p_entries" to texts(shelfIds), "p_name" to (name?.let(::JsonPrimitive) ?: JsonNull), "p_stack" to (into?.let(::JsonPrimitive) ?: JsonNull))
        } catch (e: PostgrestRestException) {
            throw if (e.code == "42501") gone() else e
        }
        door.json.decodeFromString<String>(answer)
    }

    override suspend fun unstack(shelfIds: List<String>) = door.signedIn {
        for (part in shelfIds.chunked(IN_AN_ADDRESS)) client.from("user_books").update(buildJsonObject { put("stack_id", JsonNull) }) { filter { isIn("id", part) } }
    }

    override suspend fun renameStack(id: String, name: String?) = door.signedIn {
        val changed = client.from("book_stacks").update(buildJsonObject {
            if (name != null) put("name", name)
            put("auto_name", name == null)
        }) {
            filter { eq("id", id) }
            select(Columns.raw("id"))
        }
        if (door.rows(changed.data).isEmpty()) throw gone()
    }

    override suspend fun removeStack(id: String) = door.signedIn {
        client.from("book_stacks").delete { filter { eq("id", id) } }
        Unit
    }

    override suspend fun orderStack(id: String, shelfIds: List<String>) = door.signedIn {
        door.call("reorder_stack", "p_stack" to JsonPrimitive(id), "p_entries" to texts(shelfIds))
        Unit
    }

    private fun texts(all: List<String>) = JsonArray(all.map(::JsonPrimitive))

    private fun gone() = BackendError(404, BackendError.GONE, "No such stack")

    private companion object {
        /** Ids go in the question's address, which has room for so many. */
        const val IN_AN_ADDRESS = 200
    }
}
