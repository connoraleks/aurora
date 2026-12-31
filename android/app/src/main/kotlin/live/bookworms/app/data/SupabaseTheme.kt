package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.decodeFromJsonElement
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Reads

/** Your look, through Supabase (ProfileSpaceAPI.swift). */
internal class SupabaseTheme(private val door: SupabaseDoor) : ThemeBackend {
    private val client = door.client
    private val json = door.json

    override suspend fun look(): Look = door.signedIn { me ->
        door.rows(client.from("user_settings").select(Columns.raw(Reads.SETTINGS_COLUMNS)) { filter { eq("user_id", me) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<Look>(it) } ?: Look()
    }

    override suspend fun pageTheme(): SavedTheme? = door.signedIn { me ->
        door.rows(client.from("profile_pages").select(Columns.raw(Reads.PAGE_THEME_COLUMNS)) { filter { eq("user_id", me) } }.data)
            .firstOrNull()?.let { json.decodeFromJsonElement<SavedTheme>(it) }
    }

    override suspend fun glowBooks(userId: String): List<GlowBook> = door.signedIn {
        val space = space(userId)
        (listOfNotNull(space?.book()) + space.top()).distinctBy { it.id }
    }

    override suspend fun myTheme(userId: String): MyTheme = coroutineScope {
        val page = async { pageTheme() }
        val look = async {
            try {
                look()
            } catch (_: BackendError) {
                null
            }
        }
        val space = door.signedIn { space(userId) }
        val saved = page.await()
        val note = (space?.get("theme_book") as? JsonObject)?.text("note")
        MyTheme(
            Worn(saved?.page ?: PageTheme(), saved?.appWide ?: true, space?.book(), note.orEmpty(), look.await()),
            status = (space?.get("status") as? JsonObject)?.text("text").orEmpty(),
            top = space.top(),
        )
    }

    override suspend fun saveTheme(from: Worn, to: Worn) = save("profile_pages", from.changes(to))

    override suspend fun saveLook(from: Look, to: Look) = save("user_settings", from.changes(to))

    private suspend fun save(table: String, changes: JsonObject) {
        if (changes.isEmpty()) return
        door.signedIn { me -> client.from(table).upsert(JsonObject(mapOf("user_id" to JsonPrimitive(me)) + changes)) { onConflict = "user_id" } }
    }

    /** What your page shows besides its theme, or null when there's no page. */
    private suspend fun space(userId: String) = json.parseToJsonElement(door.call("profile_space", "p_user" to JsonPrimitive(userId))) as? JsonObject

    private fun JsonObject.book(): GlowBook? = get("theme_book")?.let { door.orNothing<GlowBook>(it) }

    private fun JsonObject?.top(): List<GlowBook> = (this?.get("top_books") as? JsonArray).orEmpty().mapNotNull { door.orNothing<GlowBook>(it) }

    private fun JsonObject.text(name: String): String? = (get(name) as? JsonPrimitive)?.contentOrNull
}
