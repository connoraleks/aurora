package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.postgrest.query.filter.PostgrestFilterBuilder
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubRole
import live.bookworms.rules.InviteState
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.RoomLook

/** Looking after a club, at the database: the same questions and changes as the iPhone app's. What you may change is decided there. */
internal class SupabaseClubCare(private val door: SupabaseDoor) : ClubCareBackend {
    private val client = door.client

    private fun club(id: String) = "p_club" to JsonPrimitive(id)
    private fun user(id: String) = "p_user" to JsonPrimitive(id)

    @Serializable
    private data class Option(
        val id: String, val username: String, @SerialName("display_name") val name: String, @SerialName("avatar_url") val picture: String? = null,
        @SerialName("is_friend") val friend: Boolean = false, val state: String,
    )

    override suspend fun inviteOptions(clubId: String, words: String?): List<InviteOption> = door.signedIn {
        door.readable<Option>(door.rows(door.call("club_invite_options", club(clubId), "p_query" to (words?.let(::JsonPrimitive) ?: JsonNull))))
            .map { InviteOption(Person(it.id, it.username, it.name, it.picture), it.friend, InviteState.of(it.state)) }
    }

    @Serializable
    private data class Asked(val id: String, @SerialName("invitee_id") val userId: String, val username: String, @SerialName("display_name") val name: String, @SerialName("avatar_url") val picture: String? = null)

    override suspend fun pendingInvites(clubId: String): List<PendingInvite> = door.signedIn {
        door.readable<Asked>(door.rows(door.call("club_pending_invites", club(clubId)))).map { PendingInvite(it.id, Person(it.userId, it.username, it.name, it.picture)) }
    }

    override suspend fun inviteToClub(clubId: String, userId: String): String = door.signedIn { door.json.parseToJsonElement(door.call("invite_to_club", club(clubId), user(userId))).jsonPrimitive.content }
    override suspend fun cancelInvite(id: String) = does("cancel_club_invite", "p_invite" to JsonPrimitive(id))

    private suspend fun does(function: String, vararg params: Pair<String, JsonPrimitive>) = door.signedIn {
        door.call(function, *params)
        Unit
    }

    @Serializable
    private data class Link(
        val id: String, val code: String, val role: ClubRole, @SerialName("expires_at") val expiresAt: String, @SerialName("max_uses") val most: Int? = null,
        @SerialName("use_count") val used: Int = 0, @SerialName("for_share") val forShare: Boolean = false,
    )

    override suspend fun inviteLinks(clubId: String): List<InviteLink> = door.signedIn {
        val answer = client.from("club_invites").select(Columns.raw(Reads.CLUB_INVITE_COLUMNS)) {
            filter {
                eq("club_id", clubId)
                exact("revoked_at", null)
                gt("expires_at", Instant.now())
            }
            order("created_at", Order.DESCENDING)
        }
        door.readable<Link>(door.rows(answer.data)).map { InviteLink(it.id, it.code, it.role, it.expiresAt, it.most, it.used, it.forShare) }
    }

    override suspend fun makeInviteLink(clubId: String, role: ClubRole, until: Instant) = door.signedIn {
        client.from("club_invites").insert(buildJsonObject {
            put("club_id", clubId)
            put("role", role.key)
            put("expires_at", "$until")
        })
        Unit
    }

    override suspend fun revokeInviteLink(id: String) = change("club_invites", now("revoked_at")) { eq("id", id) }

    private fun now(column: String) = buildJsonObject { put(column, "${Instant.now()}") }

    private suspend fun change(table: String, to: JsonObject, which: PostgrestFilterBuilder.() -> Unit) = door.signedIn {
        door.found(client.from(table).update(to) {
            filter(which)
            select(Columns.list("id"))
        }.data)
    }

    override suspend fun describeClub(clubId: String, name: String, description: String?) = change("clubs", buildJsonObject {
        put("name", name.trim())
        put("description", description?.trim()?.ifEmpty { null })
    }) { eq("id", clubId) }

    override suspend fun saveClubLook(clubId: String, look: ClubLook, was: ClubLook) = dress(clubId, look.stored, was.stored)
    override suspend fun saveClubRoom(clubId: String, look: RoomLook, was: RoomLook) = dress(clubId, look.stored, was.stored)

    private suspend fun dress(clubId: String, now: JsonObject, was: JsonObject) {
        val changes = now.filter { (column, value) -> was[column] != value }
        if (changes.isNotEmpty()) change("clubs", JsonObject(changes)) { eq("id", clubId) }
    }

    override suspend fun clubSwitches(clubId: String): Set<ClubSwitch> = door.signedIn {
        val rows = door.rows(client.from("clubs").select(Columns.list(ClubSwitch.entries.map { it.column })) { filter { eq("id", clubId) } }.data)
        val club = (rows.firstOrNull() ?: throw door.notYours()).jsonObject
        ClubSwitch.entries.filter { club.getValue(it.column).jsonPrimitive.boolean }.toSet()
    }

    override suspend fun setClubSwitch(clubId: String, which: ClubSwitch, on: Boolean) = change("clubs", buildJsonObject { put(which.column, on) }) { eq("id", clubId) }
    override suspend fun setClubRole(clubId: String, userId: String, role: ClubRole) = does("set_club_member_role", club(clubId), user(userId), "p_role" to JsonPrimitive(role.key))
    override suspend fun handOverClub(clubId: String, userId: String) = does("transfer_club_ownership", club(clubId), "p_new_owner" to JsonPrimitive(userId))

    override suspend fun takeOutOfClub(clubId: String, userId: String) = door.signedIn {
        door.found(client.from("club_memberships").delete {
            filter {
                eq("club_id", clubId)
                eq("user_id", userId)
            }
            select(Columns.list("user_id"))
        }.data)
    }

    override suspend fun deleteClub(clubId: String) = door.signedIn {
        door.found(client.from("clubs").delete {
            filter { eq("id", clubId) }
            select(Columns.list("id"))
        }.data)
    }

    override suspend fun reportClub(clubId: String, reason: ReportReason, details: String?) = door.report("club", clubId, reason, details)

    override suspend fun openReports(clubId: String): Int = door.signedIn {
        door.rows(client.from("reports").select(Columns.list("id")) {
            filter {
                eq("club_id", clubId)
                eq("status", ReportStatus.Open.key)
            }
        }.data).size
    }

    @Serializable
    private data class Named(@SerialName("display_name") val name: String)

    @Serializable
    private data class ReportRow(
        val id: String, @SerialName("subject_type") val kind: String, @SerialName("subject_id") val about: String, val reason: String, val details: String? = null,
        val status: String, @SerialName("created_at") val at: String, val reporter: Named? = null,
    )

    @Serializable
    private data class CommentRow(val id: String, @SerialName("club_book_id") val clubBookId: String, val body: String, @SerialName("hidden_at") val hiddenAt: String? = null, @SerialName("deleted_at") val deletedAt: String? = null, val author: Named? = null)

    @Serializable
    private data class MessageRow(@SerialName("report_id") val reportId: String, @SerialName("message_id") val id: String, @SerialName("author_name") val author: String? = null, val body: String, val hidden: Boolean = false, val gone: Boolean = false)

    override suspend fun clubReports(clubId: String): List<ClubReport> = door.signedIn {
        val answer = client.from("reports").select(Columns.raw(Reads.REPORT_COLUMNS)) {
            filter { eq("club_id", clubId) }
            order("status", Order.ASCENDING)
            order("created_at", Order.DESCENDING)
            limit(MOST)
        }
        val rows = door.readable<ReportRow>(door.rows(answer.data))
        coroutineScope {
            val comments = async { comments(rows.filter { it.kind == ClubReport.COMMENT }.map { it.about }.distinct()) }
            // A message's words can only be had while its report waits.
            val messages = async { if (rows.any { it.kind == ClubReport.MESSAGE && it.status == ReportStatus.Open.key }) messages(clubId) else emptyMap() }
            rows.map { row ->
                val what = if (row.kind == ClubReport.COMMENT) comments.await()[row.about] else messages.await()[row.id]
                ClubReport(
                    row.id, row.kind, ReportReason.entries.find { it.key == row.reason }?.label ?: row.reason, row.details?.trim()?.ifEmpty { null },
                    ReportStatus.entries.find { it.key == row.status } ?: ReportStatus.Handled, row.at, row.reporter?.name, what, row.about.takeIf { row.kind == ClubReport.MEETING },
                )
            }
        }
    }

    /** By their own ids. One past where you've read isn't given out. */
    private suspend fun comments(ids: List<String>): Map<String, Reported> {
        if (ids.isEmpty()) return emptyMap()
        val answer = client.from("comments").select(Columns.raw(Reads.REPORTED_COMMENT_COLUMNS)) { filter { isIn("id", ids) } }
        return door.readable<CommentRow>(door.rows(answer.data)).associate { it.id to Reported(it.id, it.author?.name ?: SOMEBODY_GONE, it.body, it.hiddenAt != null, it.deletedAt != null, it.clubBookId) }
    }

    /** By the report's id. */
    private suspend fun messages(clubId: String): Map<String, Reported> =
        door.readable<MessageRow>(door.rows(door.call("club_message_reports", club(clubId)))).associate { it.reportId to Reported(it.id, it.author ?: SOMEBODY_GONE, it.body, it.hidden, it.gone) }

    override suspend fun closeReport(clubId: String, id: String, status: ReportStatus) = change("reports", buildJsonObject { put("status", status.key) }) {
        eq("id", id)
        eq("club_id", clubId)
    }

    override suspend fun hideComment(id: String) = change("comments", now("hidden_at")) { eq("id", id) }
    override suspend fun hideMessage(id: String) = does("hide_message", "p_message" to JsonPrimitive(id), "p_hidden" to JsonPrimitive(true))

    private companion object {
        const val MOST = 100L
        const val SOMEBODY_GONE = "Former member"

        val ClubRole.key: String get() = name.lowercase()

        val ClubSwitch.column: String
            get() = when (this) {
                ClubSwitch.Chat -> "chat_on"
                ClubSwitch.Sharing -> "members_share"
                ClubSwitch.Superlatives -> "superlatives"
            }

        val ReportStatus.key: String
            get() = when (this) {
                ReportStatus.Open -> "open"
                ReportStatus.Handled -> "actioned"
                ReportStatus.Dismissed -> "dismissed"
            }
    }
}
