package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.Comment
import live.bookworms.rules.Discussion
import live.bookworms.rules.FinishTime
import live.bookworms.rules.LastHere
import live.bookworms.rules.Passage
import live.bookworms.rules.Percent
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Spot

/** A club's discussion at the database: the same questions and changes as the iPhone app's. Row-level security leaves out every comment that's further on than you are. */
internal class SupabaseDiscussion(private val door: SupabaseDoor) : DiscussionBackend {
    private val client = door.client
    private val comments get() = client.from("comments")

    @Serializable
    private class About(val id: String, @SerialName("club_id") val clubId: String, val status: String, val book: BookRow)

    @Serializable
    private class Counted(@SerialName("locked_count") val locked: Int = 0, @SerialName("viewer_percent") val reached: Double = 0.0, @SerialName("next_locked_percent") val next: Double? = null)

    @Serializable
    private class Marked(val passages: JsonArray)

    private fun of(clubBookId: String) = "p_club_book" to JsonPrimitive(clubBookId)

    override suspend fun discussion(clubBookId: String): Talk? = door.signedIn {
        coroutineScope {
            val about = async { door.rows(client.from("club_books").select(Columns.raw(Reads.DISCUSSION_BOOK_COLUMNS)) { filter { eq("id", clubBookId) } }.data) }
            val said = async {
                door.rows(comments.select(Columns.raw(Reads.COMMENT_COLUMNS)) {
                    filter { eq("club_book_id", clubBookId) }
                    order("anchor_percent", Order.ASCENDING)
                    order("created_at", Order.ASCENDING)
                    limit(MOST)
                }.data)
            }
            val marked = async { door.json.decodeFromString<Marked>(door.call("club_passages", of(clubBookId), "p_reached" to JsonNull)).passages }
            val counts = async { door.rows(door.call("discussion_summary", of(clubBookId))) }
            val club = door.readable<About>(about.await()).firstOrNull()
            val count = door.readable<Counted>(counts.await()).firstOrNull()
            if (club == null || count == null) return@coroutineScope null
            Talk(
                club.id, club.clubId, club.book.let { SpaceBook(it.id, it.title, it.authors, it.coverUrl) }, club.status == FINISHED, club.book.pageCount,
                door.readable<Comment>(said.await()), door.readable<Passage>(marked.await()), count.locked, count.next, count.reached,
            )
        }
    }

    override suspend fun visitDiscussion(clubBookId: String): LastHere = door.signedIn {
        door.readable<LastHere>(door.rows(door.call("visit_discussion", of(clubBookId)))).firstOrNull() ?: LastHere()
    }

    override suspend fun clubFinishTimes(clubBookId: String): List<FinishTime> = door.signedIn { door.readable(door.rows(door.call("club_finish_times", of(clubBookId)))) }

    override suspend fun comment(clubBookId: String, said: NewComment) = posting {
        comments.insert(buildJsonObject {
            put("club_book_id", clubBookId)
            put("parent_id", said.parentId)
            put("passage_id", said.passageId)
            put("body", said.words.trim())
            put("anchor_percent", Percent.clamp(said.anchor))
            put("anchor_label", label(said.label))
        })
    }

    override suspend fun markPassage(clubBookId: String, spot: Spot, words: String) = posting {
        door.call(
            "mark_passage", of(clubBookId), "p_kind" to JsonPrimitive(spot.kind.key), "p_quote" to JsonNull, "p_from" to JsonPrimitive(minOf(spot.from, spot.to)), "p_to" to JsonPrimitive(spot.to),
            "p_label" to (label(spot.label)?.let(::JsonPrimitive) ?: JsonNull), "p_reaction" to JsonNull, "p_comment" to JsonPrimitive(words.trim()),
        )
    }

    /** As much of a chapter's name as a comment can have on it. */
    private fun label(name: String?): String? = name?.trim()?.ifEmpty { null }?.let { it.substring(0, it.offsetByCodePoints(0, minOf(200, it.codePointCount(0, it.length)))) }

    private suspend fun posting(work: suspend () -> Unit) = try {
        door.signedIn { work() }
    } catch (e: BackendError) {
        throw if (e.isUnsure) e else BackendError(e.status, e.code, "The comment wasn't taken", forReader = Discussion.postProblem(e.code))
    }

    @Serializable
    private class Said(val id: String, val body: String)

    override suspend fun yourComments(clubBookId: String): Map<String, String> = door.signedIn { me ->
        val answer = comments.select(Columns.list("id", "body")) {
            filter {
                eq("club_book_id", clubBookId)
                eq("author_id", me)
            }
        }
        door.readable<Said>(door.rows(answer.data)).associate { it.id to it.body }
    }

    override suspend fun editComment(id: String, words: String) = change(id, buildJsonObject { put("body", words.trim()) })
    override suspend fun deleteComment(id: String) = change(id, buildJsonObject { put("deleted_at", Instant.now().toString()) })
    override suspend fun showComment(id: String) = change(id, buildJsonObject { put("hidden_at", JsonNull) })

    private suspend fun change(id: String, to: JsonObject) = door.signedIn {
        door.found(comments.update(to) {
            filter { eq("id", id) }
            select(Columns.list("id"))
        }.data)
    }

    override suspend fun react(commentId: String, kind: String, on: Boolean) = door.signedIn { me ->
        val given = client.from("comment_reactions")
        if (on) given.upsert(buildJsonObject {
            put("comment_id", commentId)
            put("kind", kind)
        }) {
            onConflict = "comment_id,user_id,kind"
            ignoreDuplicates = true
        } else given.delete {
            filter {
                eq("comment_id", commentId)
                eq("user_id", me)
                eq("kind", kind)
            }
        }
        Unit
    }

    override suspend fun reactToPassage(passageId: String, kind: String, on: Boolean) = door.signedIn {
        door.call("set_passage_reaction", "p_passage" to JsonPrimitive(passageId), "p_kind" to JsonPrimitive(kind), "p_on" to JsonPrimitive(on), "p_reached" to JsonNull)
        Unit
    }

    override suspend fun reportComment(id: String, reason: ReportReason, details: String?) = door.report(ClubReport.COMMENT, id, reason, details)

    @Serializable
    private class New(@SerialName("club_book_id") val clubBookId: String, @SerialName("new_comments") val count: Int)

    override suspend fun newComments(clubId: String): Map<String, Int> = door.signedIn {
        door.readable<New>(door.rows(door.call("club_discussion_new", "p_club" to JsonPrimitive(clubId)))).associate { it.clubBookId to it.count }
    }

    override suspend fun setClubCover(clubBookId: String, coverUrl: String?) = door.signedIn {
        door.call("set_club_book_cover", of(clubBookId), "p_cover_url" to (coverUrl?.let(::JsonPrimitive) ?: JsonNull))
        Unit
    }

    private companion object {
        /** As many as the iPhone app and the website ask for. */
        const val MOST = 500L
        const val FINISHED = "finished"
    }
}
