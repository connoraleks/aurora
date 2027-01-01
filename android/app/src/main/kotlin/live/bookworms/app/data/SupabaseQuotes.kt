package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import java.time.Instant
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.ReportReason

/** Saved passages, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseQuotes(private val door: SupabaseDoor) : QuotesBackend {
    private val client = door.client

    override suspend fun quotes(bookId: String): BookQuotes = door.signedIn { door.json.decodeFromString(door.call("book_quotes", "p_book" to JsonPrimitive(bookId))) }

    override suspend fun addQuote(bookId: String, quote: NewQuote) = limited(ODD) {
        client.from("quotes").insert(buildJsonObject {
            put("book_id", bookId)
            put("source", "manual")
            fields(quote)
        })
    }

    override suspend fun changeQuote(id: String, quote: NewQuote) = limited(ODD) { change(id, buildJsonObject { fields(quote) }) }

    override suspend fun pinQuote(id: String, pinned: Boolean) = limited(FULL) {
        change(id, buildJsonObject { put("pinned_at", if (pinned) Instant.now().toString() else null) })
    }

    override suspend fun deleteQuote(id: String) = door.signedIn {
        client.from("quotes").delete { filter { eq("id", id) } }
        Unit
    }

    override suspend fun reportQuote(id: String, reason: ReportReason, details: String?) = door.report("quote", id, reason, details)

    @Serializable
    private class Read(val id: String, val status: String, val club: Club)

    @Serializable
    private class Club(val id: String, val name: String)

    override suspend fun clubsReading(bookId: String): List<ClubRead> = door.signedIn {
        val answer = client.from("club_books").select(Columns.raw("id, status, club:clubs!inner(id, name)")) { filter { eq("book_id", bookId) } }
        door.readable<Read>(door.rows(answer.data)).map { ClubRead(it.id, it.club.name, it.status, it.club.id) }
    }

    override suspend fun postQuote(clubBookId: String, words: String, percent: Double, label: String?) = door.signedIn {
        client.from("comments").insert(buildJsonObject {
            put("club_book_id", clubBookId)
            put("parent_id", JsonNull)
            put("body", words)
            put("anchor_percent", percent)
            put("anchor_label", label)
        })
        Unit
    }

    @Serializable
    private class Said(val body: String)

    override suspend fun hasPosted(clubBookId: String, words: String, percent: Double): Boolean = door.signedIn { me ->
        val answer = client.from("comments").select(Columns.list("body")) {
            filter {
                eq("club_book_id", clubBookId)
                eq("author_id", me)
                eq("anchor_percent", percent)
            }
        }
        door.readable<Said>(door.rows(answer.data)).any { it.body == words }
    }

    /** All of it, so that a note or a place taken away goes there too. */
    private fun JsonObjectBuilder.fields(quote: NewQuote) {
        put("body", quote.body)
        put("note", quote.note)
        put("percent", quote.place.percent)
        put("place_label", quote.place.label)
        put("visibility", if (quote.onlyMe) "private" else "shelf")
    }

    private suspend fun change(id: String, to: JsonObject) {
        val answer = client.from("quotes").update(to) {
            filter { eq("id", id) }
            select(Columns.list("id"))
        }
        if (door.rows(answer.data).isEmpty()) throw BackendError(404, BackendError.GONE, "It isn't there anymore")
    }

    /** The database says its limits in words: 100 to a book, and three pinned. Anything else it won't have is [otherwise]. */
    private suspend fun limited(otherwise: String, work: suspend () -> Unit) = try {
        door.signedIn { work() }
    } catch (e: BackendError) {
        throw if (e.code == "23514") BackendError(e.status, e.code, "Over a limit", forReader = e.message?.takeIf { "at most" in it || "can be pinned" in it } ?: otherwise) else e
    }

    private companion object {
        const val ODD = "That quote couldn't be saved. Check its length and where it is in the book."
        const val FULL = "Three quotes can be pinned. Unpin one first."
    }
}

/** For us to look at. The same one a second time is waiting already. */
internal suspend fun SupabaseDoor.report(kind: String, id: String, reason: ReportReason, details: String?) = signedIn {
    try {
        client.from("reports").insert(buildJsonObject {
            put("subject_type", kind)
            put("subject_id", id)
            put("reason", reason.key)
            put("details", details?.trim()?.take(2000)?.ifEmpty { null })
        })
    } catch (e: PostgrestRestException) {
        if (e.code != "23505") throw e
    }
    Unit
}
