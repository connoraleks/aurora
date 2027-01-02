package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.filter.PostgrestFilterBuilder
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.rules.ReadWhen

/** A club's books at the database, changed as the iPhone app does. Who may is decided there. */
internal class SupabaseClubBooks(private val door: SupabaseDoor) : ClubBooksBackend {
    private val books get() = door.client.from("club_books")

    override suspend fun startClubBook(clubBookId: String, finishBy: String?) = door.signedIn {
        door.call("start_club_book", "p_club_book" to JsonPrimitive(clubBookId), "p_finish_by" to (finishBy?.let(::JsonPrimitive) ?: JsonNull))
        Unit
    }

    override suspend fun finishClubBook(clubId: String, clubBookId: String) = change(status(FINISHED)) {
        eq("id", clubBookId)
        eq("club_id", clubId)
    }

    override suspend fun dropClubBook(clubId: String, clubBookId: String) = take(clubId, clubBookId, UPCOMING)

    override suspend fun chooseClubBook(clubId: String, bookId: String, now: Boolean) = door.signedIn {
        suspend fun put(status: String, stays: Boolean) = books.upsert(buildJsonObject {
            put("club_id", clubId)
            put("book_id", bookId)
            put("status", status)
        }) {
            onConflict = "club_id,book_id"
            ignoreDuplicates = stays
        }
        if (now) {
            // Picked again it's left as it is, or it would have begun today.
            books.update(status(FINISHED)) {
                filter {
                    eq("club_id", clubId)
                    eq("status", CURRENT)
                    neq("book_id", bookId)
                }
            }
            put(CURRENT, stays = false)
        } else {
            put(UPCOMING, stays = true)
            books.update(status(UPCOMING)) {
                filter {
                    eq("club_id", clubId)
                    eq("status", FINISHED)
                    eq("book_id", bookId)
                }
            }
        }
        Unit
    }

    override suspend fun setClubFinishDay(clubBookId: String, day: String?) = change(buildJsonObject { put("finish_by", day) }) { eq("id", clubBookId) }

    override suspend fun clubFinishDay(clubBookId: String): String? = door.signedIn {
        val rows = door.rows(books.select(Columns.list("finish_by")) { filter { eq("id", clubBookId) } }.data)
        rows.firstOrNull()?.jsonObject?.get("finish_by")?.jsonPrimitive?.contentOrNull
    }

    override suspend fun addPastBooks(clubId: String, books: List<PastBook>): Int = door.signedIn {
        val past = buildJsonArray {
            for ((id, read) in books) addJsonObject {
                put("book_id", id)
                put("year", read.year)
                put("month", read.month)
            }
        }
        door.call("add_past_club_books", "p_club" to JsonPrimitive(clubId), "p_books" to past).trim().toInt()
    }

    override suspend fun setReadWhen(clubId: String, clubBookId: String, read: ReadWhen) = change(
        buildJsonObject {
            put("read_year", read.year)
            put("read_month", read.month)
        },
    ) {
        eq("id", clubBookId)
        eq("club_id", clubId)
        eq("status", FINISHED)
    }

    override suspend fun setFavorite(clubBookId: String, on: Boolean) = door.signedIn {
        door.call("set_club_favorite", "p_club_book" to JsonPrimitive(clubBookId), "p_on" to JsonPrimitive(on))
        Unit
    }

    override suspend fun removeFinished(clubId: String, clubBookId: String) = take(clubId, clubBookId, FINISHED)

    /** Takes one off while it's still what it was. */
    private suspend fun take(clubId: String, clubBookId: String, status: String) = door.signedIn {
        door.found(books.delete {
            filter {
                eq("id", clubBookId)
                eq("club_id", clubId)
                eq("status", status)
            }
            select(Columns.list("id"))
        }.data)
    }

    private fun status(to: String) = buildJsonObject { put("status", to) }

    private suspend fun change(to: JsonObject, which: PostgrestFilterBuilder.() -> Unit) = door.signedIn {
        door.found(books.update(to) {
            filter(which)
            select(Columns.list("id"))
        }.data)
    }

    private companion object {
        const val CURRENT = "current"
        const val UPCOMING = "upcoming"
        const val FINISHED = "finished"
    }
}
