package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.Reads
import live.bookworms.rules.SpaceBook

/** A club's library: what's in it from the database, and finding and adding free books at the website, which knows who has an edition. */
internal class SupabaseClubLibrary(private val door: SupabaseDoor, private val website: Website) : ClubLibraryBackend {
    private val books get() = door.client.from("club_library_books")

    @Serializable
    private data class Row(@SerialName("added_by") val addedBy: String? = null, @SerialName("created_at") val addedAt: String, val book: Book? = null) {
        fun entry() = book?.run { LibraryBook(SpaceBook(id, title, authors, coverUrl), year, ebook, audiobook, addedBy, addedAt) }
    }

    @Serializable
    private data class Book(
        val id: String,
        val title: String,
        val authors: List<String> = emptyList(),
        @SerialName("cover_url") val coverUrl: String? = null,
        @SerialName("published_year") val year: Int? = null,
        @SerialName("standard_ebooks_id") val ebook: String? = null,
        @SerialName("librivox_id") val audiobook: String? = null,
    )

    @Serializable
    private data class CopyRow(
        @SerialName("user_id") val userId: String,
        @SerialName("book_id") val bookId: String,
        val status: String,
        @SerialName("progress_percent") val percent: Double = 0.0,
        val rating: Int? = null,
    )

    override suspend fun clubLibrary(clubId: String): List<LibraryBook> = door.signedIn {
        val answer = books.select(Columns.raw(Reads.CLUB_LIBRARY_COLUMNS)) {
            filter { eq("club_id", clubId) }
            order("created_at", Order.DESCENDING)
            limit(MOST)
        }
        door.readable<Row>(door.rows(answer.data)).mapNotNull { it.entry() }
    }

    override suspend fun libraryCount(clubId: String): Int = door.signedIn {
        door.rows(books.select(Columns.list("book_id")) { filter { eq("club_id", clubId) } }.data).size
    }

    override suspend fun libraryCopies(bookIds: Collection<String>, userIds: Collection<String>): List<ClubLibrary.Copy> {
        if (bookIds.isEmpty() || userIds.isEmpty()) return emptyList()
        return door.signedIn {
            val answer = door.client.from("user_books").select(Columns.raw(Reads.CLUB_LIBRARY_COPY_COLUMNS)) {
                filter {
                    isIn("book_id", bookIds.toList())
                    isIn("user_id", userIds.toList())
                }
                limit(MOST_COPIES)
            }
            door.readable<CopyRow>(door.rows(answer.data)).map { ClubLibrary.Copy(it.userId, it.bookId, it.status, it.percent, it.rating) }
        }
    }

    override suspend fun freeBooks(clubId: String, words: String): List<FreeBook> = door.asked {
        door.readable(website.get("books/free", "club" to clubId, "q" to words).jsonObject.getValue("results").jsonArray)
    }

    override suspend fun addToLibrary(clubId: String, book: FreeBook) {
        website.post("clubs/$clubId/library", buildJsonObject { if (book.bookId != null) put("bookId", book.bookId) else book.candidate?.let { put("candidate", it) } })
    }

    override suspend fun removeFromLibrary(clubId: String, bookId: String) = door.signedIn {
        door.found(books.delete {
            select(Columns.list("book_id"))
            filter {
                eq("club_id", clubId)
                eq("book_id", bookId)
            }
        }.data)
    }

    private companion object {
        // The iPhone app's.
        const val MOST = 200L
        const val MOST_COPIES = 1000L
    }
}
