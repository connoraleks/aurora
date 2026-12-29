package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A book up for a vote. [votes] is null until you may see the count. */
@Serializable
data class PickVoteBook(
    val id: String,
    val title: String,
    val authors: List<String>? = null,
    @SerialName("cover_url") val coverUrl: String? = null,
    val votes: Int? = null,
)

/** "Help me pick": friends vote on what you read next (src/domain/pick-vote.ts). */
object PickVotes {
    const val MIN = 2
    const val MAX = 4
    const val DEFAULT_HOURS = 72

    /** How long a vote stays open, in hours. */
    val LENGTHS = listOf(24 to "1 day", 72 to "3 days", 168 to "1 week")
    const val TITLE = "Help me pick"
    const val INVITE = "Can't decide what to read next? Send friends a link and let them vote. They don't need an account."
    const val NOTE = "Anyone with the link sees your name, these books and, once they've voted, the count. You see how many votes each book gets, never who voted for what."

    private val problems = mapOf(
        "pick_vote_needs_two_to_four" to "Pick two to four books.",
        "pick_vote_not_your_book" to "One of those books isn't in your library anymore, or is private. Pick another.",
        "pick_vote_already_open" to "You already have a vote open. End it before you start another.",
        "pick_vote_rate_limit" to "That's a lot of votes for one day. Try again tomorrow.",
        "pick_vote_not_found" to "This vote isn't here anymore.",
        "pick_vote_is_yours" to "This is your own vote. Send the link to a friend.",
        "pick_vote_closed" to "Voting has closed.",
        "pick_vote_no_such_book" to "That book isn't up for the vote anymore. Pick another.",
        "pick_vote_full" to "This vote is full.",
    )

    /** What a refusal from the database means. Null when it isn't one of these. */
    fun problem(message: String): String? = problems.entries.firstOrNull { it.key in message }?.value

    fun address(code: String): String = "bookworms.live/pick/$code"

    /** What friends are asked. */
    fun heading(name: String): String = "What should $name read next?"

    fun showsCounts(books: List<PickVoteBook>): Boolean = books.any { it.votes != null }

    /** The book or books ahead. None while nobody has voted. */
    fun leaders(books: List<PickVoteBook>): List<PickVoteBook> {
        val most = books.maxOfOrNull { it.votes ?: 0 } ?: 0
        return if (most > 0) books.filter { it.votes == most } else emptyList()
    }

    fun votesLabel(count: Int): String = if (count == 0) "No votes" else Words.counted(count, "vote")

    /** To the nearest day or hour, so a fresh three-day vote says three. */
    fun timeLeft(closesAt: Instant, now: Instant): String {
        val minutes = Duration.between(now, closesAt).toMillis() / 60_000.0
        val hours = Math.round(minutes / 60)
        val days = Math.round(hours / 24.0)
        return when {
            minutes <= 0 -> "Voting has closed"
            minutes < 60 -> "Closes in less than an hour"
            hours < 24 -> "Closes in ${if (hours == 1L) "1 hour" else "$hours hours"}"
            else -> "Closes in ${if (days == 1L) "1 day" else "$days days"}"
        }
    }

    /** How it stands, or went. */
    fun result(books: List<PickVoteBook>, closed: Boolean): String {
        val leaders = leaders(books)
        return when (leaders.size) {
            0 -> if (closed) "Nobody voted this time" else "No votes yet"
            1 -> if (closed) "The pick: ${leaders[0].title}" else "${leaders[0].title} is ahead"
            else -> if (closed) "A tie: ${leaders.joinToString(" and ") { it.title }}" else "It's a tie so far"
        }
    }
}
