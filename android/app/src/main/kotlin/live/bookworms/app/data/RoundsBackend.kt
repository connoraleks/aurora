package live.bookworms.app.data

import kotlinx.serialization.Serializable
import live.bookworms.rules.Person
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus
import live.bookworms.rules.VoteTurn

/** A club's vote on its next book. Everybody nominates up to [each] books. [winner] is a book's id. */
data class VoteRound(val id: String, val title: String, val status: VoteStatus, val each: Int, val winner: String? = null, val closedAt: String? = null)

/** A book in the vote, and why. [club]: it came from the wishlists. [by] is null when the database doesn't say who they are. */
data class Nomination(val id: String, val book: SpaceBook, val by: Person? = null, val byId: String? = null, val club: Boolean = false, val pitch: String? = null)

/** What the count gave a book. [firsts] are its first places, and [lowest] is the worst place a ballot gave it. */
data class RoundResult(val nominationId: String, val points: Int, val firsts: Int, val ballots: Int, val lowest: Int)

/** All there is to a round: its books in the order they came in, your [ballot] (their ids, your favorite first), how many voted while it's open, and the count after it, the winner first. */
data class RoundDetail(val round: VoteRound, val nominations: List<Nomination>, val ballot: List<String> = emptyList(), val votesIn: Int = 0, val results: List<RoundResult> = emptyList())

/** What a club picked last, and out of how many. */
@Serializable
data class LastPick(val bookId: String, val nominations: Int)

/** A club of yours that takes nominations. */
data class OpenRound(val id: String, val clubId: String, val club: String, val title: String)

/**
 * Clubs picking their next book. Everybody in one nominates and ranks, and who runs it opens and
 * closes. Of ballots you get only your own. What can't be changed is [ClubCareBackend.NOT_YOURS].
 */
interface RoundsBackend {
    /** The newest twenty, the latest first. */
    suspend fun rounds(clubId: String): List<VoteRound>

    suspend fun roundDetail(round: VoteRound): RoundDetail

    /** What the open one asks of you. Null when none is. */
    suspend fun roundTurn(clubId: String): VoteTurn?

    /** Null when nothing was picked yet, or the last round ended without a winner. */
    suspend fun lastPick(clubId: String): LastPick?

    suspend fun openRounds(): List<OpenRound>

    /** What the club could vote on next, from everybody's wishlists, yours too: eight at most, the most wanted first. */
    suspend fun voteBooks(clubId: String): List<Wish>

    /** Takes nominations, with these [books] from the wishlists in it. Without a [title] the database names it. The club is told. */
    suspend fun startRound(clubId: String, title: String, each: Int, books: List<String>)

    /** To its next step, if it's still at [from]. Closing it picks the winner. The club is told. */
    suspend fun advanceRound(id: String, from: VoteStatus)

    /** The votes so far are gone with it. */
    suspend fun reopenNominations(id: String)

    suspend fun cancelRound(id: String)

    suspend fun nominate(roundId: String, bookId: String, pitch: String?)

    suspend fun withdraw(nominationId: String)

    /** Takes the place of the one you sent before. */
    suspend fun castBallot(roundId: String, order: List<String>)

    /** The [count] books most of you want, into the open round or a new one. */
    suspend fun nominateTop(clubId: String, count: Int)

    companion object {
        /** What the database calls one that's there already: a second open round, or a book in it twice. */
        const val THERE_ALREADY = "23505"

        // What it takes.
        const val LONGEST_TITLE = 120
        const val LONGEST_PITCH = 500
        const val MOST_EACH = 10
        const val MOST_RANKED = 50
    }
}
