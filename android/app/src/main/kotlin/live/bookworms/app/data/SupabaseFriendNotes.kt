package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.postgrest.query.PostgrestRequestBuilder
import java.time.Instant
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.FriendNotes
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Person
import live.bookworms.rules.Reads
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook

/** What friends send each other with a book, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseFriendNotes(private val door: SupabaseDoor) : FriendNotesBackend {
    private val client = door.client

    @Serializable
    private data class Row(
        val id: String,
        val kind: String,
        val percent: Double? = null,
        val body: String? = null,
        @SerialName("created_at") val at: String,
        @SerialName("reached_at") val reachedAt: String? = null,
        val outcome: String? = null,
        val author: Person? = null,
        val recipient: Person? = null,
        val book: JsonElement? = null,
    ) {
        /** Null for one of a kind this version doesn't know. */
        fun note(): FriendNote? = FriendNote(id, NoteKind.of(kind) ?: return null, percent, body, at, reachedAt, outcome == "added", author, recipient, SpaceBook.of(book))
    }

    @Serializable
    private data class Ahead(
        val id: String,
        @SerialName("created_at") val at: String,
        val percent: Double,
        @SerialName("book_id") val bookId: String,
        @SerialName("book_title") val title: String,
        @SerialName("book_authors") val authors: List<String> = emptyList(),
        @SerialName("book_cover_url") val cover: String? = null,
        @SerialName("author_id") val authorId: String,
        @SerialName("author_username") val username: String,
        @SerialName("author_display_name") val name: String,
        @SerialName("author_avatar_url") val avatar: String? = null,
    )

    private suspend fun rows(me: String, which: PostgrestRequestBuilder.() -> Unit): List<Row> =
        door.readable<Row>(door.rows(client.from("friend_notes").select(Columns.raw(Reads.FRIEND_NOTE_COLUMNS)) {
            filter { eq("recipient_id", me) }
            which()
        }.data))

    private suspend fun waiting(bookId: String?): List<WaitingNote> =
        door.readable<Ahead>(door.rows(door.call("waiting_notes", "p_book" to JsonPrimitive(bookId)))).map {
            WaitingNote(it.id, it.at, it.percent, SpaceBook(it.bookId, it.title, it.authors, it.cover), Person(it.authorId, it.username, it.name, it.avatar))
        }

    override suspend fun notesForYou(since: Instant): NotesForYou = door.signedIn { me ->
        coroutineScope {
            val recommended = async {
                rows(me) {
                    filter {
                        eq("kind", NoteKind.Recommend.key)
                        exact("outcome", null)
                    }
                    order("created_at", Order.DESCENDING)
                    limit(30)
                }
            }
            val reached = async {
                rows(me) {
                    filter {
                        eq("kind", NoteKind.Spot.key)
                        gte("reached_at", "$since")
                    }
                    order("reached_at", Order.DESCENDING)
                    limit(20)
                }
            }
            val waiting = async { waiting(null) }
            NotesForYou(recommended.await().mapNotNull { it.note() }, reached.await().mapNotNull { it.note() }, waiting.await())
        }
    }

    override suspend fun bookNotes(bookId: String): BookNotes = door.signedIn { me ->
        coroutineScope {
            val received = async {
                rows(me) {
                    filter { eq("book_id", bookId) }
                    order("created_at", Order.DESCENDING)
                    limit(100)
                }
            }
            val sent = async { sent(bookId) }
            val waiting = async { waiting(bookId) }
            // What you put away is out of the way here too.
            BookNotes(received.await().filter { it.outcome != "dismissed" }.mapNotNull { it.note() }, sent.await(), waiting.await())
        }
    }

    private suspend fun sent(bookId: String): List<FriendNote> = door.readable<Row>(door.rows(door.call("sent_friend_notes", "p_book" to JsonPrimitive(bookId)))).mapNotNull { it.note() }

    override suspend fun sentNotes(bookId: String): List<FriendNote> = door.signedIn { sent(bookId) }

    override suspend fun sendFriendNote(to: String, bookId: String, kind: NoteKind, percent: Int?, words: String?) = door.signedIn {
        try {
            client.from("friend_notes").insert(buildJsonObject {
                put("recipient_id", to)
                put("book_id", bookId)
                put("kind", kind.key)
                put("percent", percent)
                put("body", words?.trim()?.ifEmpty { null })
            })
        } catch (e: PostgrestRestException) {
            throw BackendError(e.statusCode, e.code.orEmpty(), "The note wasn't taken", forReader = FriendNotes.says(e.error))
        }
        Unit
    }

    override suspend fun deleteFriendNote(id: String) = door.signedIn {
        if (door.call("delete_friend_note", "p_note" to JsonPrimitive(id)).trim() != "true") throw BackendError(404, BackendError.GONE, "No such note")
    }

    override suspend fun dismissRecommendation(id: String) = door.signedIn {
        door.call("dismiss_recommendation", "p_note" to JsonPrimitive(id))
        Unit
    }

    override suspend fun reportFriendNote(id: String, reason: ReportReason, details: String?) = door.report("friend_note", id, reason, details)
}
