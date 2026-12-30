package live.bookworms.app.data

import java.time.ZoneId
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement

/** Your numbers and your history, worked out by the website, and the days you mark as read. */
internal class SupabaseStats(private val door: SupabaseDoor, private val website: Website) : StatsBackend {
    override suspend fun stats(zone: ZoneId): ReadingStats = door.asked { door.json.decodeFromJsonElement(website.get("stats", "tz" to zone.id)) }

    override suspend fun history(month: String?, zone: ZoneId): ReadingHistory = door.asked {
        door.json.decodeFromJsonElement(website.get("history", *listOfNotNull("tz" to zone.id, month?.let { "month" to it }).toTypedArray()))
    }

    override suspend fun fixDay(day: String, zone: ZoneId) = door.signedIn {
        door.call("fix_streak_day", "p_day" to JsonPrimitive(day), "p_tz" to JsonPrimitive(zone.id))
        Unit
    }

    override suspend fun unfixDay(day: String) = door.signedIn {
        door.call("unfix_streak_day", "p_day" to JsonPrimitive(day))
        Unit
    }
}
