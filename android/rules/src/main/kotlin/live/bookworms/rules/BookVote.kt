package live.bookworms.rules

import java.time.Duration
import java.time.Instant
import kotlinx.serialization.Serializable

/** Where a vote on a club's next book is: its three steps, in order. */
enum class VoteStatus(val key: String) {
    Nominating("nominating"), Voting("voting"), Closed("closed");

    companion object {
        /** Null for one this version doesn't know. */
        fun of(key: String): VoteStatus? = entries.find { it.key == key }
    }
}

@Serializable
data class VoteMember(val id: String, val name: String, val isAdmin: Boolean)

/** A book put forward [by] somebody. The [club]'s own come from the wishlists, and are nobody's turn. */
data class PutForward(val by: String?, val club: Boolean)

/** The open vote as far as it asks something of you. [done]: you voted, or put a book forward. */
@Serializable
data class VoteTurn(val voting: Boolean, val done: Boolean) {
    val yours: Boolean get() = !done
}

/** What changing a vote asks first. */
data class VoteQuestion(val question: String, val detail: String)

/** What a tie is decided by. [lowest] is the worst place a ballot gave it. */
@Serializable
data class TiedBook(val title: String, val points: Int, val lowest: Int, val firsts: Int)

/**
 * What a club's vote on its next book says at each step, so everybody can tell where it is, who has
 * had a turn and what comes next (src/domain/book-vote.ts).
 */
object BookVote {
    val STEPS = listOf("Nominate", "Vote", "Winner")

    /** Under the button of a first vote. */
    const val CAN_CHANGE = "You can change your vote until voting closes."
    const val VOTE_IN = "Your vote is in"
    const val BACK_QUESTION = "Go back to nominations?"

    /** The database's word for a vote on a book that isn't there anymore. */
    const val BOOKS_CHANGED = "22023"

    /** Named only when it's one or two: a longer list reads like a scolding. */
    private const val NAMED = 2
    private val NEWS: Duration = Duration.ofDays(7)

    /** Who in the club has put something forward, and who hasn't. */
    fun nominators(members: List<VoteMember>, puts: List<PutForward>): Pair<List<VoteMember>, List<VoteMember>> {
        val ids = puts.filter { !it.club }.mapTo(HashSet()) { it.by }
        return members.partition { it.id in ids }
    }

    /** "2 of 3 have nominated. Waiting on Priya." */
    fun nominatedLine(members: List<VoteMember>, puts: List<PutForward>, me: String?): String {
        val (done, waiting) = nominators(members, puts)
        val line = "${done.size} of ${members.size} ${if (done.size == 1) "has" else "have"} nominated."
        return when {
            waiting.isEmpty() -> "Everyone has nominated."
            done.isEmpty() -> "Nobody has nominated yet."
            waiting.size > NAMED -> line
            else -> "$line Waiting on ${named(waiting, me)}."
        }
    }

    private fun named(members: List<VoteMember>, me: String?) = Words.listed(members.map { if (it.id == me) "you" else Words.firstName(it.name) })

    fun votedLine(voted: Int, members: Int): String = when {
        voted <= 0 -> "Nobody has voted yet."
        voted >= members -> "Everyone has voted."
        else -> "$voted of $members ${if (voted == 1) "has" else "have"} voted."
    }

    /** Why a vote wasn't saved. */
    fun ballotError(code: String?): String = when (code) {
        BOOKS_CHANGED -> "The books changed. Check the list, then vote again."
        "42501" -> "Voting isn't open right now."
        else -> "Couldn't save your vote. Try again."
    }

    /** What to do while nominations are open, and who moves the vote on. */
    fun nominatingHelp(each: Int, members: List<VoteMember>, me: String?): String {
        val admins = members.filter { it.isAdmin }
        val who = if (admins.size in 1..NAMED) Words.listed(admins.map { Words.firstName(it.name) }, "or") else "an admin"
        val next = if (admins.any { it.id == me }) "Open voting when everyone's had a turn." else "Voting starts when $who opens it."
        return "Suggest up to ${Words.counted(each, "book")}. $next"
    }

    /** What to do on the ballot, with so many books in your order and so many out of it. [changing] one that was sent. */
    fun votingHelp(ranked: Int, left: Int, changing: Boolean): String = when {
        changing -> "Change what you like. Your old vote counts until you save."
        ranked == 0 -> "Tap the books in the order you want them, your favorite first."
        left > 0 -> "Tap the rest in order. A book you leave out gets no points."
        ranked > 1 -> "That's all of them. Drag to change the order."
        else -> "That's the only book this time."
    }

    /** Over the books when the first step is looked back at. */
    fun onTheBallot(status: VoteStatus, books: Int): String = when {
        status == VoteStatus.Voting -> if (books == 1) "This is the book to vote on." else "These are the $books books to vote on."
        books == 1 -> "This was the only book."
        else -> "The vote was between these $books books."
    }

    /** Over your order when the second one is. */
    fun howYouVoted(first: String?): String = if (first == null) "You didn't vote in this round." else "$first was your first pick."

    /** The empty place a tapped book goes to. */
    fun nextPlace(ranked: Int): String = if (ranked == 0) "Your favorite" else "Your next one"

    /** Over the books that aren't in the order. */
    fun trayTitle(ranked: Int): String = if (ranked == 0) "On the ballot" else "Left out for now"

    fun firstPick(title: String): String = "$title is your first pick."

    /** After voting. */
    fun winnerWait(everyone: Boolean, isAdmin: Boolean): String = when {
        !everyone -> "The winner shows here once voting closes."
        isAdmin -> "Close voting to see the winner."
        else -> "The winner shows here once an admin closes voting."
    }

    /** The order with one book at another [place] (0 is first), the rest closing up around it. */
    fun movedTo(order: List<String>, id: String, place: Int): List<String> = (order - id).let { rest -> rest.toMutableList().apply { add(place.coerceIn(0, rest.size), id) } }

    /** Before voting opens: what's in it, who hasn't had a turn, and that it can be undone. */
    fun openVotingQuestion(members: List<VoteMember>, puts: List<PutForward>, me: String?): VoteQuestion {
        val waiting = nominators(members, puts).second
        val missing = when (waiting.size) {
            0 -> ""
            1 -> "${named(waiting, me).replaceFirstChar(Char::uppercaseChar)} ${if (waiting[0].id == me) "haven't" else "hasn't"} nominated yet. "
            2 -> "${named(waiting, me).replaceFirstChar(Char::uppercaseChar)} haven't nominated yet. "
            else -> "${waiting.size} people haven't nominated yet. "
        }
        return VoteQuestion(
            if (puts.size == 1) "Open voting on this one book?" else "Open voting on these ${puts.size} books?",
            "${missing}Nobody can add books while voting is open, but you can go back to nominations.",
        )
    }

    /** Before going back: the books stay, the votes don't. */
    fun backDetail(voted: Int): String = "The books stay, and everyone can add more." + when {
        voted <= 0 -> ""
        voted == 1 -> " The 1 vote so far is cleared, since the books can change."
        else -> " The $voted votes so far are cleared, since the books can change."
    }

    /** "3 people voted. It's in the club's Up next." [place] is where the winner is among the club's books. */
    fun winnerLine(ballots: Int, nominations: Int, place: String?): String = when {
        ballots > 0 -> "${if (ballots == 1) "1 person" else "$ballots people"} voted."
        nominations == 1 -> "Chosen without a vote."
        else -> "Closed before anyone voted."
    } + when (place) {
        "current" -> " The club is reading it now."
        "upcoming" -> " It's in the club's Up next."
        else -> ""
    }

    /** For a week, and as long as it waits in Up next, the winner leads the page. After that it's below, as the last round. */
    fun winnerIsNews(closedAt: Instant?, place: String?, now: Instant): Boolean = closedAt != null && (place == "upcoming" || Duration.between(closedAt, now) < NEWS)

    fun winnerTitle(title: String, ballots: Int, place: String?): String = when {
        place == "current" -> "You're all reading $title"
        ballots > 0 -> "$title won"
        else -> "$title is next"
    }

    /** "13 points, 3 first places" */
    fun pointsLine(points: Int, firsts: Int): String = Words.counted(points, "point") + if (firsts > 0) ", ${Words.counted(firsts, "first place")}" else ""

    /** Why the winner is over a book with as many points. Null when there is none. The winner is first. */
    fun tieLine(results: List<TiedBook>): String? {
        val won = results.firstOrNull() ?: return null
        val next = results.getOrNull(1) ?: return null
        if (won.points == 0 || won.points != next.points) return null
        val why = when {
            won.lowest < next.lowest -> "because nobody ranked it lower than ${Words.ordinal(won.lowest)}"
            won.firsts > next.firsts -> "with more 1st places"
            else -> "because it was nominated first"
        }
        return "${won.title} and ${next.title} tied on points. ${won.title} won $why."
    }

    /**
     * The ballot as it shows: the order this phone [kept], or else the one [sent], without books that
     * left the round. A kept order whose books are all gone is no order at all.
     */
    fun ballotOrder(kept: List<String>?, sent: List<String>, books: List<String>): List<String> {
        val here = { ids: List<String> -> ids.filter { it in books } }
        return if (kept != null && (kept.isEmpty() || here(kept).isNotEmpty())) here(kept) else here(sent)
    }

    /** Under an order that was changed and not sent: it isn't lost, and it doesn't count yet. */
    fun unsentLine(voted: Boolean): String = "Not ${if (voted) "saved" else "sent"} yet. This device keeps your order."
}
