package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.ClubShowing
import live.bookworms.rules.Person
import live.bookworms.rules.Race
import live.bookworms.rules.ReadWhen
import live.bookworms.rules.Reads
import live.bookworms.rules.RoomLook
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Superlatives

/** Clubs, at the database: the same questions and changes as the iPhone app's. Row-level security leaves out every club you aren't in. */
internal class SupabaseClubs(private val door: SupabaseDoor) : ClubsBackend {
    private val client = door.client

    @Serializable
    private data class Mine(val role: ClubRole, val clubs: Row) {
        @Serializable
        data class Row(val id: String, val name: String, val description: String? = null, @SerialName("club_memberships") val memberships: List<Counted> = emptyList())

        @Serializable
        data class Counted(val count: Int)
    }

    @Serializable
    private data class LookRow(val id: String? = null, val emblem: JsonElement? = null, val motto: JsonElement? = null, val color: JsonElement? = null) {
        fun look() = ClubLook.of(emblem, motto, color)
    }

    override suspend fun myClubs(): List<MyClub> = door.signedIn { me ->
        coroutineScope {
            // Asked apart, so that the list never fails over a club's look.
            val looks = async { orNone<LookRow> { client.from("clubs").select(Columns.raw("id, emblem, motto")).data } }
            val answer = client.from("club_memberships").select(Columns.raw(Reads.MY_CLUB_COLUMNS)) {
                filter { eq("user_id", me) }
                order("joined_at", Order.ASCENDING)
            }
            val found = looks.await().associate { it.id to it.look() }
            door.readable<Mine>(door.rows(answer.data)).map { (role, club) -> MyClub(club.id, club.name, role, club.memberships.firstOrNull()?.count ?: 0, club.description.words(), found[club.id] ?: ClubLook()) }
        }
    }

    private suspend inline fun <reified T> orNone(crossinline ask: suspend () -> String): List<T> = try {
        door.asked { door.rows(ask()).mapNotNull { door.orNothing<T>(it) } }
    } catch (_: BackendError) {
        emptyList()
    }

    private fun String?.words() = this?.trim()?.ifEmpty { null }

    @Serializable
    private data class CardRow(
        @SerialName("club_id") val clubId: String,
        @SerialName("club_book_id") val clubBookId: String? = null,
        @SerialName("book_id") val bookId: String? = null,
        @SerialName("book_title") val title: String? = null,
        @SerialName("book_authors") val authors: List<String>? = null,
        @SerialName("cover_url") val cover: String? = null,
        @SerialName("my_percent") val mine: Double? = null,
        @SerialName("my_status") val status: String? = null,
        @SerialName("average_percent") val average: Double? = null,
        val readers: Int = 0,
        @SerialName("new_comments") val newComments: Int = 0,
        @SerialName("meeting_id") val meetingId: String? = null,
        @SerialName("meeting_starts_at") val meetingAt: String? = null,
        @SerialName("meeting_timezone") val meetingZone: String? = null,
        @SerialName("round_status") val round: String? = null,
        val nominations: Int = 0,
    ) {
        fun card() = ClubCard(
            clubId, if (bookId != null && title != null) SpaceBook(bookId, title, authors.orEmpty(), cover) else null, clubBookId,
            if (status == FINISHED) 100.0 else mine, average, readers, newComments,
            if (meetingId != null && meetingAt != null) NextMeeting(meetingId, meetingAt, meetingZone ?: "UTC") else null, round?.let { ClubRound(it == "voting", nominations) },
        )
    }

    override suspend fun clubCards(): Map<String, ClubCard> = door.signedIn { door.readable<CardRow>(door.rows(door.call("club_cards"))).associate { it.clubId to it.card() } }

    @Serializable
    private data class Invited(
        val id: String,
        @SerialName("club_id") val clubId: String,
        @SerialName("club_name") val club: String,
        @SerialName("club_description") val description: String? = null,
        @SerialName("member_count") val members: Int = 0,
        @SerialName("current_book_title") val book: String? = null,
        @SerialName("current_book_cover") val cover: String? = null,
        @SerialName("inviter_name") val inviter: String? = null,
    )

    override suspend fun clubInvitations(): List<ClubInvitation> = door.signedIn {
        door.readable<Invited>(door.rows(door.call("my_club_invites"))).map { row -> ClubInvitation(row.id, row.clubId, row.club, row.members, row.description.words(), row.book?.let { InvitedBook(it, row.cover) }, row.inviter) }
    }

    override suspend fun createClub(name: String, description: String?): String = door.signedIn {
        id(door.call("create_club", "p_name" to JsonPrimitive(name.trim()), "p_description" to (description.words()?.let(::JsonPrimitive) ?: JsonNull)))
    }

    /** The one id a function answers with. */
    private fun id(answer: String): String = door.json.parseToJsonElement(answer).jsonPrimitive.content

    @Serializable
    private data class Preview(@SerialName("club_id") val clubId: String, @SerialName("club_name") val name: String, @SerialName("member_count") val members: Int, val role: ClubRole)

    override suspend fun previewInvite(code: String): InvitePreview? = door.signedIn {
        val rows = door.rows(door.call("preview_club_invite", "p_code" to JsonPrimitive(code)))
        door.readable<Preview>(rows).firstOrNull()?.let { InvitePreview(it.clubId, it.name, it.members, it.role, door.orNothing<LookRow>(rows.first())?.look() ?: ClubLook(), ClubShowing.of(rows.first().jsonObject["showing"])) }
    }

    override suspend fun clubShowing(clubId: String): ClubShowing? = door.signedIn { ClubShowing.of(door.json.parseToJsonElement(door.call("club_showing", "p_club" to JsonPrimitive(clubId)))) }

    override suspend fun shareClubLink(clubId: String): String = door.signedIn { id(door.call("share_club_link", "p_club" to JsonPrimitive(clubId))) }

    override suspend fun redeemInvite(code: String): String = door.signedIn { id(door.call("redeem_club_invite", "p_code" to JsonPrimitive(code))) }

    override suspend fun answerInvitation(id: String, accept: Boolean) = door.signedIn {
        door.call("respond_to_club_invite", "p_invite" to JsonPrimitive(id), "p_accept" to JsonPrimitive(accept))
        Unit
    }

    override suspend fun undoDecline(id: String) = door.signedIn {
        door.call("undo_decline_club_invite", "p_invite" to JsonPrimitive(id))
        Unit
    }

    @Serializable
    private data class Named(val id: String, val name: String, val description: String? = null)

    @Serializable
    private data class MemberRow(@SerialName("user_id") val userId: String, val role: ClubRole, @SerialName("joined_at") val joinedAt: String, val profile: Profile? = null) {
        @Serializable
        data class Profile(val username: String, @SerialName("display_name") val name: String, @SerialName("avatar_url") val picture: String? = null)
    }

    @Serializable
    private data class BookRow(val id: String, val status: String, val book: FriendBookRow? = null, @SerialName("started_at") val startedAt: String? = null, @SerialName("finish_by") val finishBy: String? = null, @SerialName("is_favorite") val favorite: Boolean = false, @SerialName("read_year") val year: Int? = null, @SerialName("read_month") val month: Int? = null) {
        fun book() = book?.let { ClubBook(id, SpaceBook(it.id, it.title, it.authors, it.cover), status == CURRENT, startedAt, finishBy, favorite, ReadWhen(year, month)) }
    }

    @Serializable
    private data class RoomRow(@SerialName("room_shelf") val shelf: JsonElement? = null, @SerialName("room_keepsakes") val keepsakes: JsonElement? = null)

    override suspend fun club(id: String): Club? = door.signedIn { me ->
        coroutineScope {
            val named = async { door.rows(client.from("clubs").select(Columns.raw("id, name, description")) { filter { eq("id", id) } }.data) }
            val look = async { orNone<LookRow> { client.from("clubs").select(Columns.raw(Reads.CLUB_LOOK_COLUMNS)) { filter { eq("id", id) } }.data } }
            val members = async {
                door.rows(client.from("club_memberships").select(Columns.raw(Reads.CLUB_MEMBER_COLUMNS)) {
                    filter { eq("club_id", id) }
                    order("joined_at", Order.ASCENDING)
                }.data)
            }
            val books = async {
                door.rows(client.from("club_books").select(Columns.raw(Reads.CLUB_BOOK_COLUMNS)) {
                    filter {
                        eq("club_id", id)
                        isIn("status", listOf(CURRENT, "upcoming"))
                    }
                    order("created_at", Order.DESCENDING)
                }.data)
            }
            val finished = async {
                door.rows(client.from("club_books").select(Columns.raw(Reads.CLUB_BOOK_COLUMNS)) {
                    filter {
                        eq("club_id", id)
                        eq("status", FINISHED)
                    }
                    order("read_year", Order.DESCENDING, nullsFirst = false)
                    order("read_month", Order.DESCENDING, nullsFirst = false)
                    order("started_at", Order.DESCENDING, nullsFirst = false)
                    order("created_at", Order.DESCENDING)
                }.data)
            }
            val room = async { orNone<RoomRow> { client.from("clubs").select(Columns.raw(Reads.CLUB_ROOM_COLUMNS)) { filter { eq("id", id) } }.data } }
            val club = door.readable<Named>(named.await()).firstOrNull()
            val people = door.readable<MemberRow>(members.await()).map { row -> ClubMember(row.userId, row.role, row.joinedAt, row.profile?.let { Person(row.userId, it.username, it.name, it.picture) }) }
            val role = people.find { it.userId == me }?.role
            if (club == null || role == null) return@coroutineScope null
            Club(
                club.id, club.name, role, club.description.words(), look.await().firstOrNull()?.look() ?: ClubLook(), people,
                door.readable<BookRow>(books.await()).mapNotNull { it.book() }, door.readable<BookRow>(finished.await()).mapNotNull { it.book() },
                room.await().firstOrNull()?.let { RoomLook.of(it.shelf, it.keepsakes) } ?: RoomLook(),
            )
        }
    }

    @Serializable
    private data class PlaceRow(@SerialName("user_id") val userId: String, @SerialName("progress_percent") val percent: Double = 0.0, val status: String, @SerialName("week_ago_percent") val weekAgo: Double = 0.0)

    override suspend fun clubPlaces(clubBookId: String): List<ClubPlace> = door.signedIn {
        door.readable<PlaceRow>(door.rows(door.call("club_race", "p_club_book" to JsonPrimitive(clubBookId)))).filter { it.status != "want_to_read" || it.percent > 0 }
            .map { ClubPlace(it.userId, if (it.status == FINISHED) 100.0 else it.percent, it.status == FINISHED, it.weekAgo) }
    }

    private fun asked(id: String, zone: ZoneId) = arrayOf("p_club" to JsonPrimitive(id), "p_tz" to JsonPrimitive(zone.id))

    override suspend fun clubRoom(id: String, zone: ZoneId): ClubRoom? = door.signedIn { ClubRoom.of(door.json.parseToJsonElement(door.call("club_room", *asked(id, zone)))) }

    override suspend fun clubSuperlatives(id: String): Superlatives? = door.signedIn { Superlatives.of(door.json.parseToJsonElement(door.call("club_superlatives", "p_club" to JsonPrimitive(id)))) }

    @Serializable
    private data class WeekRow(@SerialName("user_id") val userId: String, @SerialName("days_this_week") val days: Int = 0, @SerialName("books_this_year") val books: Int = 0, val streak: Int = 0)

    override suspend fun clubWeeks(id: String, zone: ZoneId): List<Race.Week> = door.signedIn {
        door.readable<WeekRow>(door.rows(door.call("club_leaderboard", *asked(id, zone)))).map { Race.Week(it.userId, it.days, it.books, it.streak) }
    }

    private companion object {
        const val CURRENT = "current"
        const val FINISHED = "finished"
    }
}
