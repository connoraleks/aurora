package live.bookworms.app.data

import java.time.Instant
import live.bookworms.rules.NoteKind
import live.bookworms.rules.Person
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook

/**
 * A recommendation, or a note at a spot you may read: one of yours, or one you've got to. Who can't
 * be found is null. When their reading isn't yours to see, one you sent is never [added] or reached.
 */
data class FriendNote(
    val id: String, val kind: NoteKind, val percent: Double?, val body: String?, val at: String, val reachedAt: String? = null, val added: Boolean = false, val author: Person?, val recipient: Person?, val book: SpaceBook?,
)

/** A note further on in a book: who left it and where. What it says isn't told before you're there. */
data class WaitingNote(val id: String, val at: String, val percent: Double, val book: SpaceBook, val author: Person)

/** What friends sent you that's open: recommendations you haven't answered, notes you got to lately, and those still ahead. */
data class NotesForYou(val recommended: List<FriendNote> = emptyList(), val reached: List<FriendNote> = emptyList(), val waiting: List<WaitingNote> = emptyList())

/** All there is between you and your friends about one book, the newest first. */
data class BookNotes(val received: List<FriendNote> = emptyList(), val sent: List<FriendNote> = emptyList(), val waiting: List<WaitingNote> = emptyList())

/** Recommending a book to a friend, and leaving them a note at a spot in it. The database decides who may read what, and when. */
interface FriendNotesBackend {
    /** Notes you got to count [since] then. */
    suspend fun notesForYou(since: Instant): NotesForYou

    suspend fun bookNotes(bookId: String): BookNotes

    /** Yours alone, also to a friend whose reading you can't see. */
    suspend fun sentNotes(bookId: String): List<FriendNote>

    /** A note at a spot has its [percent], and a recommendation none. They're told. */
    suspend fun sendFriendNote(to: String, bookId: String, kind: NoteKind, percent: Int?, words: String?)

    /** One of yours, or one that was sent to you: it's gone for both. */
    suspend fun deleteFriendNote(id: String)

    /** Puts a recommendation away. Who sent it isn't told. */
    suspend fun dismissRecommendation(id: String)

    suspend fun reportFriendNote(id: String, reason: ReportReason, details: String?)

    companion object {
        /** You've recommended this book to them before. */
        const val SENT_ALREADY = "23505"

        /** You've sent as many as a day takes. */
        const val TOO_MANY = "P0001"
    }
}
