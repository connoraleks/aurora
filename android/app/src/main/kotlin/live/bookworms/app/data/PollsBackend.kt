package live.bookworms.app.data

import java.time.Instant
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.Person

/** One of a poll's answers. */
data class PollOption(val id: String, val label: String)

/** Somebody picked an option. */
data class PollVote(val optionId: String, val userId: String)

/** A question to the club. [many]: you may pick any, and otherwise one. [by] is null when the database doesn't say who they are. */
data class Poll(
    val id: String,
    val question: String,
    val many: Boolean,
    val options: List<PollOption>,
    val votes: List<PollVote> = emptyList(),
    val by: Person? = null,
    val byId: String? = null,
    val closesAt: String? = null,
    val closedAt: String? = null,
) {
    fun isOpen(now: Instant): Boolean = closedAt == null && isStillOpen(closesAt, now)

    fun count(optionId: String): Int = votes.count { it.optionId == optionId }

    /** What this person picked. */
    fun picksOf(userId: String): Set<String> = votes.filter { it.userId == userId }.mapTo(LinkedHashSet()) { it.optionId }

    /** How many people voted, each of them once. */
    val voters: Int get() = votes.distinctBy { it.userId }.size
}

internal fun isStillOpen(closesAt: String?, now: Instant) = closesAt == null || MeetingTimes.moment(closesAt)?.let { it > now } != false

/**
 * What a club asks itself. Anybody in it may ask and vote, and who asked or runs the club closes and
 * deletes. What can't be changed is [ClubCareBackend.NOT_YOURS]: it isn't yours, it's gone, or the
 * poll is closed.
 */
interface PollsBackend {
    /** The newest thirty, the latest first. */
    suspend fun polls(clubId: String): List<Poll>

    suspend fun openPolls(clubId: String): Int

    /** The club is told of it. */
    suspend fun createPoll(clubId: String, question: String, options: List<String>, many: Boolean)

    /** In a poll where you pick one, which takes the place of what you picked before. Null takes your vote back. */
    suspend fun pickOne(pollId: String, optionId: String?)

    /** In a poll where you pick any. */
    suspend fun pickAny(optionId: String, on: Boolean)

    suspend fun closePoll(id: String)

    suspend fun deletePoll(id: String)

    companion object {
        /** What the database calls an option that isn't there, or not anymore. */
        const val NO_SUCH_OPTION = "23503"

        // What it takes.
        const val LONGEST_QUESTION = 300
        const val LONGEST_OPTION = 120
        const val LEAST_OPTIONS = 2
        const val MOST_OPTIONS = 10
    }
}
