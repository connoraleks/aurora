package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.Badges
import live.bookworms.rules.Notification
import live.bookworms.rules.Reads
import live.bookworms.rules.Seen

/** What's new for you, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseNotifications(private val door: SupabaseDoor) : NotificationsBackend {
    override suspend fun notifications(most: Int): List<Notification> = door.signedIn {
        val answer = door.client.from("notifications").select(Columns.raw(Reads.NOTIFICATION_COLUMNS)) {
            order("updated_at", Order.DESCENDING)
            limit(most.toLong())
        }
        door.readable<Notification>(door.rows(answer.data)).filterNot { Notification.isMessage(it.kind) }
    }

    override suspend fun badges(): Badges = door.signedIn { Badges.of(door.json.parseToJsonElement(door.call("notification_badges"))) }

    override suspend fun markRead(ids: List<String>?): Int = door.signedIn { left(door.call("mark_notifications_read", "p_ids" to (ids?.let { all -> JsonArray(all.map(::JsonPrimitive)) } ?: JsonNull))) }

    override suspend fun markSeen(where: Seen): Int = door.signedIn {
        left(door.call("mark_notifications_read_for", JsonObject(when (where) {
            is Seen.Club -> mapOf("p_club" to JsonPrimitive(where.id))
            is Seen.Discussion -> mapOf("p_club_book" to JsonPrimitive(where.clubBookId))
            Seen.Friends -> mapOf("p_friends" to JsonPrimitive(true))
        })))
    }

    override suspend fun registerPhone(address: String, version: String) = door.signedIn {
        door.call("register_push_device", "p_token" to JsonPrimitive(address), "p_app_version" to JsonPrimitive(version), "p_platform" to JsonPrimitive("android"))
        Unit
    }

    override suspend fun unregisterPhone(address: String) = door.signedIn {
        door.call("unregister_push_device", "p_token" to JsonPrimitive(address))
        Unit
    }

    private fun left(answer: String): Int = answer.trim().toIntOrNull() ?: 0
}
