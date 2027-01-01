package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.rules.BuddyMember
import live.bookworms.rules.BuddyRead
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddyWeek
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook

/** Reading together, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseBuddyReads(private val door: SupabaseDoor) : BuddyReadsBackend {
    @Serializable
    private data class Member(
        val id: String,
        val username: String,
        @SerialName("display_name") val name: String? = null,
        @SerialName("avatar_url") val avatar: String? = null,
        val status: String,
        val role: String? = null,
        val percent: Double? = null,
        val rated: Boolean = false,
        val rating: Int? = null,
    ) {
        /** Null for who has left it, or is something this version doesn't know. */
        fun member(): BuddyMember? = if (status == JOINED || status == INVITED) BuddyMember(Person(id, username, name ?: username, avatar), status == JOINED, BuddyRole.of(role), percent, rated, rating) else null
    }

    @Serializable
    private data class Row(
        val id: String,
        val ended: Boolean = false,
        @SerialName("starts_on") val starts: String? = null,
        @SerialName("ends_on") val ends: String? = null,
        @SerialName("my_status") val status: String,
        @SerialName("my_role") val role: String? = null,
        @SerialName("invited_by") val invitedBy: String? = null,
        val book: JsonElement,
        val weeks: List<JsonElement> = emptyList(),
        val members: List<JsonElement> = emptyList(),
    )

    private fun read(row: Row): BuddyRead? {
        if (row.status != JOINED && row.status != INVITED) return null
        return BuddyRead(
            row.id, row.ended, row.starts?.take(DAY), row.ends?.take(DAY), row.status == JOINED, BuddyRole.of(row.role), row.invitedBy,
            SpaceBook.of(row.book) ?: throw door.unreadable("BuddyRead", "A buddy read came without its book"),
            row.weeks.mapNotNull { door.orNothing<BuddyWeek>(it) }.map { it.copy(starts = it.starts.take(DAY), ends = it.ends.take(DAY)) },
            row.members.mapNotNull { door.orNothing<Member>(it)?.member() },
        )
    }

    override suspend fun buddyReads(): List<BuddyRead> = door.signedIn {
        door.readable<Row>(door.rows(door.call("my_buddy_reads"))).mapNotNull { row -> try { read(row) } catch (_: BackendError) { null } }
    }

    override suspend fun buddyRead(id: String): BuddyRead? = door.signedIn {
        val found = door.json.parseToJsonElement(door.call("buddy_read", "p_id" to JsonPrimitive(id)))
        if (found is JsonNull) null else read(door.json.decodeFromJsonElement<Row>(found))
    }

    /** What the database turns down is said in the reader's words. */
    private suspend fun change(name: String, vararg params: Pair<String, JsonElement>): String = door.signedIn {
        try {
            door.call(name, *params)
        } catch (e: PostgrestRestException) {
            throw BackendError(e.statusCode, e.code.orEmpty(), "The buddy read wasn't changed", forReader = FriendNotes.says(e.error))
        }
    }

    private fun ids(all: List<String>) = JsonArray(all.map(::JsonPrimitive))

    override suspend fun startBuddyRead(bookId: String, friends: List<String>, starts: String?, ends: String?): String {
        val answer = change("start_buddy_read", "p_book" to JsonPrimitive(bookId), "p_friends" to ids(friends), "p_starts_on" to JsonPrimitive(starts), "p_ends_on" to JsonPrimitive(ends))
        return door.asked { door.json.parseToJsonElement(answer).jsonPrimitive.contentOrNull ?: throw door.unreadable("BuddyRead", "A buddy read began without an id") }
    }

    override suspend fun inviteToBuddyRead(id: String, friends: List<String>) {
        change("invite_to_buddy_read", "p_id" to JsonPrimitive(id), "p_friends" to ids(friends))
    }

    override suspend fun answerBuddyRead(id: String, join: Boolean) {
        change("answer_buddy_read", "p_id" to JsonPrimitive(id), "p_join" to JsonPrimitive(join))
    }

    override suspend fun leaveBuddyRead(id: String) {
        change("leave_buddy_read", "p_id" to JsonPrimitive(id))
    }

    override suspend fun setBuddySchedule(id: String, starts: String?, ends: String?, weeks: List<BuddyWeek>) {
        change("set_buddy_read_schedule", "p_id" to JsonPrimitive(id), "p_starts_on" to JsonPrimitive(starts), "p_ends_on" to JsonPrimitive(ends), "p_weeks" to door.json.encodeToJsonElement(weeks.map { it.copy(label = it.label.trim()) }))
    }

    override suspend fun setBuddyCohost(id: String, userId: String, cohost: Boolean) {
        change("set_buddy_cohost", "p_id" to JsonPrimitive(id), "p_user" to JsonPrimitive(userId), "p_cohost" to JsonPrimitive(cohost))
    }

    override suspend fun removeFromBuddyRead(id: String, userId: String) {
        change("remove_from_buddy_read", "p_id" to JsonPrimitive(id), "p_user" to JsonPrimitive(userId))
    }

    @Serializable
    private data class Pages(@SerialName("page_count") val count: Int? = null)

    override suspend fun bookPages(bookId: String): Int? = door.signedIn {
        door.rows(door.client.from("books").select(Columns.raw("page_count")) { filter { eq("id", bookId) } }.data).firstOrNull()?.let { door.json.decodeFromJsonElement<Pages>(it).count }?.takeIf { it > 0 }
    }

    private companion object {
        const val JOINED = "joined"
        const val INVITED = "invited"

        /** The letters of a day, "2027-01-05". */
        const val DAY = 10
    }
}
