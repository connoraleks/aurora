package live.bookworms.app.data

import live.bookworms.rules.Comment
import live.bookworms.rules.FinishTime
import live.bookworms.rules.LastHere
import live.bookworms.rules.Passage
import live.bookworms.rules.ReportReason
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.Spot

/** What a club says about one of its books, as far as the database lets you read. [locked] is how many comments wait further on, the next at [nextLocked]. [reached] is how far you are, as the database sees it: all of it without the spoiler shield. */
data class Talk(
    val clubBookId: String,
    val clubId: String,
    val book: SpaceBook,
    /** Whether the club is through with it. */
    val finished: Boolean = false,
    /** How many pages it has, when that's known. Your own copy may say otherwise. */
    val pages: Int? = null,
    val comments: List<Comment> = emptyList(),
    val passages: List<Passage> = emptyList(),
    val locked: Int = 0,
    val nextLocked: Double? = null,
    val reached: Double = 0.0,
)

/** A comment to put up, open from [anchor] percent on. The database raises that to where what it answers and what it's about open. */
data class NewComment(val words: String, val anchor: Double, val label: String? = null, val parentId: String? = null, val passageId: String? = null)

/** A club's discussion of a book. Who may read and change what, the database decides: a change that isn't yours to make is [ClubCareBackend.NOT_YOURS]. */
interface DiscussionBackend {
    /** Null when it isn't there, or you aren't in the club. */
    suspend fun discussion(clubBookId: String): Talk?

    /** Notes that you were here, and says since when things are new to you. */
    suspend fun visitDiscussion(clubBookId: String): LastHere

    suspend fun clubFinishTimes(clubBookId: String): List<FinishTime>

    suspend fun comment(clubBookId: String, said: NewComment)

    /** Puts [words] up about a [spot] of the book, with what others said about the same one. */
    suspend fun markPassage(clubBookId: String, spot: Spot, words: String)

    /** All you said there, by its ids. */
    suspend fun yourComments(clubBookId: String): Map<String, String>

    suspend fun editComment(id: String, words: String)

    suspend fun deleteComment(id: String)

    /** Undoes [ClubCareBackend.hideComment]. */
    suspend fun showComment(id: String)

    suspend fun react(commentId: String, kind: String, on: Boolean)

    suspend fun reactToPassage(passageId: String, kind: String, on: Boolean)

    suspend fun reportComment(id: String, reason: ReportReason, details: String?)

    /** How many comments are new to you, by the club's books. */
    suspend fun newComments(clubId: String): Map<String, Int>

    /** The cover a club shows for its book. Null follows its owner's. */
    suspend fun setClubCover(clubBookId: String, coverUrl: String?)
}
