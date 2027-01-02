package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import java.time.Duration
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.Cheer
import live.bookworms.rules.CheeredCopy
import live.bookworms.rules.CheeredLog
import live.bookworms.rules.CheeredShelf
import live.bookworms.rules.CheeredTrophy
import live.bookworms.rules.GivenCheer
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReceivedCheer
import live.bookworms.rules.ReportReason
import live.bookworms.rules.ReviewPart
import live.bookworms.rules.Reviews

/** What somebody made of a book, as the function app.review_card gives it everywhere. */
@Serializable
internal data class ReviewRow(
    val id: String,
    val user: Person? = null,
    val book: FriendBookRow? = null,
    val status: String = "finished",
    val rating: Int? = null,
    val review: String? = null,
    @SerialName("review_has_spoilers") val spoilers: Boolean = false,
    val moods: List<String> = emptyList(),
    val pace: String? = null,
    @SerialName("finished_on") val finishedOn: String? = null,
    val at: String,
    val waits: Boolean = false,
    @SerialName("my_percent") val myPercent: Double? = null,
    val cheers: List<GivenCheer> = emptyList(),
    @SerialName("reply_count") val replies: Int = 0,
    @SerialName("last_reply") val last: Last? = null,
) {
    @Serializable
    data class Last(@SerialName("author_id") val authorId: String, @SerialName("author_name") val authorName: String, val body: String, @SerialName("created_at") val at: String)

    /** Null when its person or its book is one you may not see. */
    fun card(): ReviewCard? = if (user == null || book == null) null else ReviewCard(
        id, user, book.card(), status, at, rating, review, spoilers, moods, pace, finishedOn, waits, myPercent, cheers, replies, last?.let { LastReply(it.authorId, it.authorName, it.body, it.at) },
    )
}

/** What friends do, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseActivity(private val door: SupabaseDoor) : ActivityBackend {
    private val client = door.client

    override suspend fun reviewFeed(userIds: List<String>): List<ReviewCard> {
        if (userIds.isEmpty()) return emptyList()
        return door.signedIn {
            val answer = door.call("review_feed", "p_users" to JsonArray(userIds.map(::JsonPrimitive)), "p_days" to JsonPrimitive(FEED_DAYS), "p_limit" to JsonPrimitive(REVIEWS))
            door.readable<ReviewRow>(door.rows(answer)).mapNotNull(ReviewRow::card)
        }
    }

    @Serializable
    private data class Saved(val id: String, @SerialName("created_at") val at: String, val user: Person? = null, val book: FriendBookRow? = null)

    override suspend fun quoteSaves(userIds: List<String>): List<QuoteSave> {
        if (userIds.isEmpty()) return emptyList()
        return door.signedIn {
            val answer = client.from("quotes").select(Columns.raw(Reads.FRIEND_QUOTE_COLUMNS)) {
                filter {
                    isIn("user_id", userIds)
                    eq("visibility", "shelf")
                    gte("created_at", since(FEED_DAYS))
                }
                order("created_at", Order.DESCENDING)
                limit(QUOTES)
            }
            door.readable<Saved>(door.rows(answer.data)).mapNotNull { row -> QuoteSave(row.id, row.at, row.user ?: return@mapNotNull null, row.book?.card() ?: return@mapNotNull null) }
        }
    }

    @Serializable
    private data class Got(val emoji: String, @SerialName("created_at") val at: String, val from: Person? = null, val event: Event? = null, val copy: Copy? = null, val achievement: CheeredTrophy? = null, val shelf: CheeredShelf? = null) {
        @Serializable
        data class Event(val id: Long, val percent: Double, val book: FriendBookRow? = null)

        @Serializable
        data class Copy(val id: String, val rating: Int? = null, val review: String? = null, val book: FriendBookRow? = null)
    }

    override suspend fun cheersReceived(days: Int, limit: Int): List<ReceivedCheer> = door.signedIn { me ->
        val answer = client.from("cheers").select(Columns.raw(Reads.CHEER_RECEIVED_COLUMNS)) {
            filter {
                eq("to_user", me)
                gte("created_at", since(days))
            }
            order("created_at", Order.DESCENDING)
            limit(limit.toLong())
        }
        door.readable<Got>(door.rows(answer.data)).mapNotNull { row ->
            val from = row.from ?: return@mapNotNull null
            val cheer = Cheer.of(row.emoji) ?: return@mapNotNull null
            ReceivedCheer(from, cheer, row.at, row.event?.let { CheeredLog(it.id, it.percent, it.book?.card()) }, row.copy?.let { CheeredCopy(it.id, ReviewPart.of(it.review, it.rating), it.book?.card()) }, row.achievement, row.shelf)
                .takeIf { it.key != null }
        }
    }

    @Serializable
    private data class Cleared(@SerialName("cheers_cleared_at") val at: String? = null)

    override suspend fun cheersCleared(): String? = door.signedIn { me ->
        val answer = client.from("user_settings").select(Columns.raw("cheers_cleared_at")) { filter { eq("user_id", me) } }
        door.readable<Cleared>(door.rows(answer.data)).firstOrNull()?.at
    }

    override suspend fun clearCheers() = door.signedIn {
        door.call("clear_my_cheers")
        Unit
    }

    override suspend fun cheer(on: Cheered, cheer: Cheer, give: Boolean) = door.signedIn { me ->
        when {
            give -> try {
                client.from("cheers").insert(buildJsonObject {
                    when (on) {
                        is Cheered.Log -> put("progress_event_id", on.id)
                        is Cheered.Review -> put("user_book_id", on.copyId)
                        is Cheered.Trophy -> put("user_achievement_id", on.id)
                        is Cheered.Shelf -> put("collection_id", on.id)
                    }
                    put("emoji", cheer.key)
                })
            } catch (e: PostgrestRestException) {
                if (e.code != TAKEN) throw e
            }
            on is Cheered.Log -> takeBack("progress_event_id", "${on.id}", cheer, me)
            on is Cheered.Trophy -> takeBack("user_achievement_id", "${on.id}", cheer, me)
            on is Cheered.Shelf -> takeBack("collection_id", on.id, cheer, me)
            // One on a finished book may sit on the finish itself: both go.
            on is Cheered.Review -> door.call("uncheer_review", "p_user_book" to JsonPrimitive(on.copyId), "p_emoji" to JsonPrimitive(cheer.key))
        }
    }

    private suspend fun takeBack(from: String, id: String, cheer: Cheer, me: String) = client.from("cheers").delete {
        filter {
            eq(from, id)
            eq("emoji", cheer.key)
            eq("from_user", me)
        }
    }

    @Serializable
    private data class Feat(
        val id: Long, @SerialName("user_id") val userId: String, val key: String, val level: Int, @SerialName("level_count") val levelCount: Int,
        val yearly: Boolean, @SerialName("earned_at") val at: String, val cheers: List<GivenCheer>? = null,
    )

    override suspend fun trophyFeed(userIds: List<String>): List<EarnedTrophy> {
        if (userIds.isEmpty()) return emptyList()
        return door.signedIn {
            val answer = door.call("achievement_feed", "p_users" to JsonArray(userIds.map(::JsonPrimitive)), "p_days" to JsonPrimitive(FEED_DAYS), "p_limit" to JsonPrimitive(REVIEWS))
            val feats = door.readable<Feat>(door.rows(answer))
            if (feats.isEmpty()) return@signedIn emptyList()
            val found = client.from("profiles").select(Columns.raw(Reads.PERSON)) { filter { isIn("id", feats.map { it.userId }.distinct()) } }
            val people = door.readable<Person>(door.rows(found.data)).associateBy { it.id }
            feats.mapNotNull { EarnedTrophy(it.id, people[it.userId] ?: return@mapNotNull null, it.key, it.level, it.levelCount, it.yearly, it.at, it.cheers.orEmpty()) }
        }
    }

    @Serializable
    private data class Thread(val review: ReviewRow? = null, val replies: JsonArray = JsonArray(emptyList()))

    @Serializable
    private data class Answer(val id: String, val author: Person, val body: String, @SerialName("created_at") val at: String)

    override suspend fun review(copyId: String): ReviewThread? = door.signedIn {
        val answer = door.call("review_thread", "p_user_book" to JsonPrimitive(copyId)).ifBlank { "null" }
        val row = door.json.parseToJsonElement(answer)
        if (row is JsonNull) return@signedIn null
        val thread = door.orNothing<Thread>(row)
        val card = thread?.review?.card() ?: throw door.unreadable("review", "The review couldn't be read")
        ReviewThread(card, door.readable<Answer>(thread.replies).map { Reply(it.id, it.author, it.body, it.at) })
    }

    override suspend fun answer(copyId: String, words: String) = door.signedIn {
        try {
            client.from("review_replies").insert(buildJsonObject {
                put("user_book_id", copyId)
                put("body", words.trim())
            })
        } catch (e: PostgrestRestException) {
            throw BackendError(e.statusCode, e.code.orEmpty(), "The reply wasn't taken", forReader = Reviews.replyError(e.error))
        }
        Unit
    }

    override suspend fun removeReply(id: String) = door.signedIn {
        val gone = client.from("review_replies").delete {
            filter { eq("id", id) }
            select(Columns.raw("id"))
        }
        if (door.rows(gone.data).isEmpty()) throw BackendError(404, BackendError.GONE, "No such reply of yours")
    }

    override suspend fun reportReply(id: String, reason: ReportReason, details: String?) = door.report("review_reply", id, reason, details)

    private fun since(days: Int) = Instant.now().minus(Duration.ofDays(days.toLong())).toString()

    private companion object {
        // The iPhone app's.
        const val FEED_DAYS = 14
        const val REVIEWS = 20
        const val QUOTES = 200L
        const val TAKEN = "23505"
    }
}
