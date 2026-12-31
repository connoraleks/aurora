package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import java.time.ZoneId
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.Trophy
import live.bookworms.rules.Unlock

/** Achievements at the database: the same questions as the iPhone app's (Achievements.swift). */
internal class SupabaseTrophies(private val door: SupabaseDoor) : TrophyBackend {
    /** Days and years are this phone's. */
    private val zone get() = "p_tz" to JsonPrimitive(ZoneId.systemDefault().id)

    override suspend fun trophies(userId: String): List<Trophy> = door.signedIn {
        door.readable<Trophy>(door.rows(door.call("achievement_board", "p_user" to JsonPrimitive(userId), zone)))
    }

    @Serializable
    private data class New(val key: String, val level: Int, val backfilled: Boolean = false)

    @Serializable
    private data class Takes(val key: String, val thresholds: List<Int>, val yearly: Boolean = false)

    override suspend fun newTrophies(): List<Unlock> = door.signedIn {
        val new = door.readable<New>(door.rows(door.call("sync_achievements", zone)))
        if (new.isEmpty()) return@signedIn emptyList()
        val takes = door.readable<Takes>(door.rows(door.client.from("achievements").select(Columns.raw("key, thresholds, yearly")).data)).associateBy { it.key }
        new.map { Unlock.of(it.key, it.level, it.backfilled, takes[it.key]?.thresholds, takes[it.key]?.yearly == true) }
    }

    override suspend fun trophiesSeen() = door.signedIn {
        door.call("mark_achievements_seen")
        Unit
    }

    override suspend fun pinTrophies(keys: List<String>) = door.signedIn {
        door.call("set_pinned_achievements", "p_keys" to JsonArray(keys.map(::JsonPrimitive)))
        Unit
    }
}
