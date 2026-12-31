package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.postgrest.query.filter.FilterOperator
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.Bookplate
import live.bookworms.rules.FriendBook
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Guestbook
import live.bookworms.rules.Person
import live.bookworms.rules.ProfileSpace
import live.bookworms.rules.PublicPage
import live.bookworms.rules.ReaderPortrait
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.SuggestionReason

/** A book as it comes with what somebody did. */
@Serializable
internal data class FriendBookRow(val id: String, val title: String, val authors: List<String> = emptyList(), @SerialName("cover_url") val cover: String? = null) {
    fun card() = FriendBook(id, title, authors.firstOrNull(), cover)
}

/**
 * Other readers, at the database: the same questions and changes as the iPhone app's. Row-level
 * security leaves out whoever a block hides and whatever somebody keeps to themselves, so a row
 * without its person or its book is one you may not see.
 */
internal class SupabasePeople(private val door: SupabaseDoor) : PeopleBackend {
    private val client = door.client

    @Serializable
    private data class Pair(val id: String, @SerialName("requester_id") val requesterId: String, val status: String, val requester: Person? = null, val addressee: Person? = null)

    @Serializable
    private data class Id(val id: String)

    override suspend fun friendships(): Friendships = door.signedIn { me ->
        val answer = client.from("friendships").select(Columns.raw(Reads.FRIENDSHIP_COLUMNS)) { order("created_at", Order.DESCENDING) }
        val (friends, waiting) = door.readable<Pair>(door.rows(answer.data)).partition { it.status == "accepted" }
        fun List<Pair>.with(other: (Pair) -> Person?) = mapNotNull { row -> other(row)?.let { Friendship(row.id, it) } }
        val (mine, theirs) = waiting.partition { it.requesterId == me }
        Friendships(friends.with { if (it.requesterId == me) it.addressee else it.requester }, theirs.with(Pair::requester), mine.with(Pair::addressee))
    }

    override suspend fun blockedPeople(): List<Person> = door.signedIn { door.readable(door.rows(door.call("my_blocks"))) }

    @Serializable
    private data class Suggested(
        val id: String,
        val username: String,
        @SerialName("display_name") val name: String,
        @SerialName("avatar_url") val picture: String? = null,
        val reason: String,
        @SerialName("club_name") val club: String? = null,
        @SerialName("mutual_friends") val mutual: Int = 0,
    )

    override suspend fun suggestedFriends(): List<SuggestedFriend> = door.signedIn {
        door.readable<Suggested>(door.rows(door.call("friend_suggestions", "p_limit" to JsonPrimitive(8)))).mapNotNull { row ->
            SuggestionReason.of(row.reason)?.let { SuggestedFriend(Person(row.id, row.username, row.name, row.picture), it, row.club, row.mutual) }
        }
    }

    override suspend fun findPeople(words: String): List<Person> {
        // Whatever could mean something in the question's address goes.
        val typed = words.lowercase().filter { it in 'a'..'z' || it in '0'..'9' || it == '_' || it == ' ' }.trim().take(40)
        if (typed.length < 2) return emptyList()
        return door.signedIn { me ->
            val answer = client.from("profiles").select(Columns.raw(Reads.PERSON)) {
                filter {
                    or {
                        ilike("username", "${typed.replace(' ', '_')}%")
                        ilike("display_name", "%$typed%")
                    }
                    neq("id", me)
                    filterNot("onboarded_at", FilterOperator.IS, null)
                }
                limit(10)
            }
            door.readable(door.rows(answer.data))
        }
    }

    @Serializable
    private data class Open(@SerialName("started_at") val startedAt: String, @SerialName("updated_at") val updatedAt: String, val via: String? = null, val user: Person? = null, val book: FriendBookRow? = null)

    override suspend fun readingNow(userIds: List<String>?): List<ReadingNow> {
        if (userIds?.isEmpty() == true) return emptyList()
        return door.signedIn { me ->
            val answer = client.from("reading_presence").select(Columns.raw(Reads.READING_NOW_COLUMNS)) {
                filter {
                    if (userIds == null) neq("user_id", me) else isIn("user_id", userIds)
                    gte("updated_at", Instant.now().minus(Duration.ofMinutes(15)).toString())
                }
                order("started_at", Order.DESCENDING)
                limit(30)
            }
            door.readable<Open>(door.rows(answer.data)).mapNotNull { row ->
                ReadingNow(row.user ?: return@mapNotNull null, row.book?.card() ?: return@mapNotNull null, row.startedAt, row.updatedAt, row.via == "log")
            }
        }
    }

    @Serializable
    private data class Logged(val id: Long, val percent: Double, @SerialName("created_at") val at: String, val user: Person? = null, val book: FriendBookRow? = null, val cheers: List<GivenCheer> = emptyList())

    override suspend fun friendLogs(userIds: List<String>): List<FriendLog> {
        if (userIds.isEmpty()) return emptyList()
        return door.signedIn {
            val answer = client.from("progress_events").select(Columns.raw(Reads.ACTIVITY_COLUMNS)) {
                filter { isIn("user_id", userIds) }
                order("created_at", Order.DESCENDING)
                limit(LOGS)
            }
            door.readable<Logged>(door.rows(answer.data)).mapNotNull { row ->
                FriendLog(row.user?.id ?: return@mapNotNull null, row.book?.card() ?: return@mapNotNull null, row.percent, row.at, row.id, row.cheers)
            }
        }
    }

    @Serializable
    private data class Around(@SerialName("user_id") val userId: String, @SerialName("active_at") val at: String)

    override suspend fun lastActive(userIds: List<String>): Map<String, String> {
        if (userIds.isEmpty()) return emptyMap()
        return door.signedIn {
            val answer = client.from("user_last_active").select(Columns.raw("user_id, active_at")) { filter { isIn("user_id", userIds) } }
            door.readable<Around>(door.rows(answer.data)).associate { it.userId to it.at }
        }
    }

    @Serializable
    private data class Profile(val bio: String? = null, @SerialName("favorite_genres") val genres: List<String> = emptyList(), val bookplate: JsonElement? = null)

    @Serializable
    private data class Access(@SerialName("can_see_shelf") val shelf: Boolean, @SerialName("accepts_friend_requests") val requests: Boolean)

    @Serializable
    private data class Member(@SerialName("user_id") val userId: String, val club: Club? = null) {
        @Serializable
        data class Club(val id: String, val name: String)
    }

    override suspend fun someone(username: String): Someone? = door.signedIn { me ->
        val found = client.from("profiles").select(Columns.raw("${Reads.PERSON_PAGE_COLUMNS}, bookplate")) { filter { eq("username", username.lowercase()) } }
        val row = door.rows(found.data).firstOrNull() ?: return@signedIn null
        val person: Person = door.orNothing(row) ?: throw door.unreadable("profile", "The profile couldn't be read")
        coroutineScope {
            val clubs = async {
                val answer = client.from("club_memberships").select(Columns.raw("user_id, club:clubs(id, name)")) { filter { isIn("user_id", listOf(me, person.id)) } }
                val (mine, theirs) = door.readable<Member>(door.rows(answer.data)).partition { it.userId == me }
                val ids = mine.mapNotNull { it.club?.id }.toSet()
                theirs.mapNotNull { it.club }.filter { it.id in ids }.map { SharedClub(it.id, it.name) }
            }
            val space = async { ProfileSpace.of(json(door.call("profile_space", "p_user" to JsonPrimitive(person.id)))) }
            val access = door.readable<Access>(door.rows(door.call("profile_access", "p_user" to JsonPrimitive(person.id)))).firstOrNull()
            val open = if (access?.shelf == true) null else PublicPage.of(json(door.call("public_page", "p_username" to JsonPrimitive(person.username))))
            val profile = door.orNothing<Profile>(row)
            Someone(person, profile?.bio?.trim()?.ifEmpty { null }, access?.shelf == true, access?.requests == true, clubs.await(), profile?.genres.orEmpty(), space.await(), open, Bookplate.of(profile?.bookplate))
        }
    }

    private fun json(answer: String): JsonElement = door.json.parseToJsonElement(answer)

    @Serializable
    private data class QuotesRow(val quotes: List<JsonElement> = emptyList(), val total: Int = 0, @SerialName("locked_count") val locked: Int = 0)

    @Serializable
    private data class QuotedBook(@SerialName("book_id") val id: String, @SerialName("book_title") val title: String, @SerialName("book_authors") val authors: List<String> = emptyList(), @SerialName("book_cover_url") val cover: String? = null)

    private fun quotes(answer: String): TheirQuotes = door.json.decodeFromString<QuotesRow>(answer).let { row ->
        val quotes = row.quotes.mapNotNull { quote ->
            val book = door.orNothing<QuotedBook>(quote) ?: return@mapNotNull null
            PageQuote(door.orNothing<SavedQuote>(quote) ?: return@mapNotNull null, SpaceBook(book.id, book.title, book.authors, book.cover))
        }
        TheirQuotes(quotes, row.total, row.locked)
    }

    override suspend fun reading(userId: String, year: Int, zone: ZoneId): TheirReading = door.signedIn {
        val who = "p_user" to JsonPrimitive(userId)
        val tz = "p_tz" to JsonPrimitive(zone.id)
        coroutineScope {
            val books = async {
                client.postgrest.rpc("profile_shelf", JsonObject(mapOf(who))) {
                    select(Columns.raw("$THEIR_COPY, book:shown_book!inner($THEIR_BOOK)"))
                    order("updated_at", Order.DESCENDING)
                    limit(MOST_BOOKS)
                }.data
            }
            val shelves = async { door.shelvesOf(userId) }
            val stacks = async { door.stackNamesOf(userId) }
            val bookcase = async { door.call("profile_bookcase", who) }
            val summary = async { door.call("reader_summary", who, tz) }
            val goal = async { door.call("reader_goal", who, "p_year" to JsonPrimitive(year), tz) }
            val portrait = async { door.call("reader_portrait", who, tz) }
            val quotes = async { door.call("reader_quotes", who, "p_limit" to JsonPrimitive(QUOTES)) }
            TheirReading(
                door.readable(door.rows(books.await())), shelves.await(), stacks.await(),
                door.readable<TheirBookcase>(door.rows(bookcase.await())).firstOrNull() ?: TheirBookcase(), door.readable<ReaderSummary>(door.rows(summary.await())).firstOrNull(), door.readable<TheirGoal>(door.rows(goal.await())).firstOrNull(), year,
                ReaderPortrait.of(json(portrait.await())), quotes(quotes.await()),
            )
        }
    }

    @Serializable
    private data class Note(val id: String, val body: String, @SerialName("created_at") val at: String, val author: JsonElement? = null)

    @Serializable
    private data class Signature(val bookplate: JsonElement? = null)

    override suspend fun guestbook(userId: String): List<GuestbookNote> = door.signedIn {
        val answer = client.from("guestbook_entries").select(Columns.raw(Reads.GUESTBOOK_COLUMNS)) {
            filter { eq("profile_id", userId) }
            order("created_at", Order.DESCENDING)
            limit(NOTES)
        }
        door.readable<Note>(door.rows(answer.data)).map { note ->
            GuestbookNote(note.id, note.body, note.at, note.author?.let { door.orNothing<Person>(it) }, Bookplate.of(note.author?.let { door.orNothing<Signature>(it) }?.bookplate))
        }
    }

    override suspend fun signGuestbook(userId: String, words: String) = door.signedIn {
        try {
            client.from("guestbook_entries").insert(buildJsonObject {
                put("profile_id", userId)
                put("body", words.trim())
            })
        } catch (e: PostgrestRestException) {
            throw BackendError(e.statusCode, e.code.orEmpty(), "The note wasn't taken", forReader = Guestbook.error(e.error))
        }
        Unit
    }

    override suspend fun removeNote(id: String) = door.signedIn {
        val gone = client.from("guestbook_entries").delete {
            filter { eq("id", id) }
            select(Columns.raw("id"))
        }
        if (door.rows(gone.data).isEmpty()) throw BackendError(404, BackendError.GONE, "No such note of yours")
    }

    override suspend fun reportNote(id: String, reason: ReportReason, details: String?) = door.report("guestbook", id, reason, details)

    override suspend fun addFriend(userId: String): Boolean = door.signedIn { me ->
        if (acceptedFrom(userId, me)) return@signedIn false
        try {
            client.from("friendships").insert(buildJsonObject { put("addressee_id", userId) })
            true
        } catch (e: PostgrestRestException) {
            // There's one of yours already, or theirs came in just now.
            if (e.code != TAKEN) throw e
            acceptedFrom(userId, me)
            false
        }
    }

    private suspend fun acceptedFrom(userId: String, me: String): Boolean {
        val accepted = client.from("friendships").update(ACCEPTED) {
            filter {
                eq("requester_id", userId)
                eq("addressee_id", me)
                eq("status", "pending")
            }
            select(Columns.raw("id"))
        }
        return door.rows(accepted.data).isNotEmpty()
    }

    override suspend fun acceptFriend(friendshipId: String) = door.signedIn {
        val accepted = client.from("friendships").update(ACCEPTED) {
            filter { eq("id", friendshipId) }
            select(Columns.raw("id"))
        }
        if (door.readable<Id>(door.rows(accepted.data)).isEmpty()) throw BackendError(404, BackendError.GONE, "No such request")
    }

    override suspend fun endFriendship(friendshipId: String) = door.signedIn {
        client.from("friendships").delete { filter { eq("id", friendshipId) } }
        Unit
    }

    override suspend fun block(userId: String) = door.signedIn {
        try {
            client.from("blocks").insert(buildJsonObject { put("blocked_id", userId) })
        } catch (e: PostgrestRestException) {
            if (e.code != TAKEN) throw e
        }
        Unit
    }

    override suspend fun unblock(userId: String) = door.signedIn {
        client.from("blocks").delete { filter { eq("blocked_id", userId) } }
        Unit
    }

    override suspend fun report(userId: String, reason: ReportReason, details: String?) = door.report("user", userId, reason, details)

    override suspend fun active() = door.signedIn {
        door.call("notification_badges")
        Unit
    }

    private companion object {
        const val TAKEN = "23505"
        const val THEIR_COPY = "id, status, progress_percent, rating, finished_on, updated_at, own_series_name, own_series_position, total_pages, own_genre, stack_id, stack_position"
        const val THEIR_BOOK = "id, title, authors, cover_url, subtitle, series_name, series_position, series_count, comic_kind, subjects, page_count"

        /** The iPhone app's. */
        const val MOST_BOOKS = 2_000L

        /** The iPhone app's. */
        const val QUOTES = 30

        /** The iPhone app's. */
        const val NOTES = 30L

        /** The iPhone app's: a reader logs often, and each friend's last place has to be among them. */
        const val LOGS = 300L
        val ACCEPTED = buildJsonObject { put("status", "accepted") }
    }
}
