package live.bookworms.rules

import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import org.junit.Assert.assertNull
import org.junit.Test

/** What a club's vote on its next book says. */
class BookVoteTest {
    @Serializable
    private data class Step(val step: Int, val name: String)

    @Test fun `goes in the website's steps`() = replay<String, Step>("vote-steps") { VoteStatus.of(it)!!.let { status -> Step(status.ordinal, BookVote.STEPS[status.ordinal]) } }
    @Test fun `doesn't know every status there'll ever be`() = assertNull(VoteStatus.of("tied"))

    @Serializable
    private data class Nominated(@SerialName("nominated_by") val by: String?, @SerialName("from_overlap") val club: Boolean)

    @Serializable
    private data class Turn(val members: List<VoteMember>, val puts: List<Nominated>, val me: String?)

    @Serializable
    private data class TurnWords(val done: List<String>, val waiting: List<String>, val line: String, val question: String, val detail: String)

    @Test fun `says whose turn it is like the website`() = replay<Turn, TurnWords>("vote-turns") { (members, puts, me) ->
        val those = puts.map { PutForward(it.by, it.club) }
        val (done, waiting) = BookVote.nominators(members, those)
        val asks = BookVote.openVotingQuestion(members, those, me)
        TurnWords(done.map { it.id }, waiting.map { it.id }, BookVote.nominatedLine(members, those, me), asks.question, asks.detail)
    }

    @Serializable
    private data class Helps(val members: List<VoteMember>, val each: Int, val me: String)

    @Test fun `says who opens voting like the website`() = replay<Helps, String>("vote-nominating") { BookVote.nominatingHelp(it.each, it.members, it.me) }

    @Serializable
    private data class Voted(val voted: Int, val members: Int)

    @Serializable
    private data class VotedWords(val line: String, val back: String)

    @Test fun `says how many voted like the website`() = replay<Voted, VotedWords>("vote-voted") { VotedWords(BookVote.votedLine(it.voted, it.members), BookVote.backDetail(it.voted)) }

    @Serializable
    private data class Now(val ranked: Int, val left: Int, val changing: Boolean)

    @Serializable
    private data class NowWords(val help: String, val next: String, val tray: String, val unsent: String)

    @Test fun `says what to do on a ballot like the website`() = replay<Now, NowWords>("vote-ballot") {
        NowWords(BookVote.votingHelp(it.ranked, it.left, it.changing), BookVote.nextPlace(it.ranked), BookVote.trayTitle(it.ranked), BookVote.unsentLine(it.changing))
    }

    @Serializable
    private data class Back(val status: String, val books: Int)

    @Test fun `looks back like the website`() = replay<Back, String>("vote-looking-back") { BookVote.onTheBallot(VoteStatus.of(it.status)!!, it.books) }

    @Serializable
    private data class OtherWords(val voted: String, val pick: String, val change: String, val sent: String, val back: String)

    @Test fun `says the rest like the website`() = replay<String?, OtherWords>("vote-words") { OtherWords(BookVote.howYouVoted(it), BookVote.firstPick(it ?: "Kindred"), BookVote.CAN_CHANGE, BookVote.VOTE_IN, BookVote.BACK_QUESTION) }

    @Serializable
    private data class Waits(val everyone: Boolean, val isAdmin: Boolean)

    @Test fun `says what everybody waits for like the website`() = replay<Waits, String>("vote-wait") { BookVote.winnerWait(it.everyone, it.isAdmin) }
    @Test fun `says why a vote wasn't saved like the website`() = replay<String?, String>("vote-refused", BookVote::ballotError)

    @Serializable
    private data class Moved(val order: List<String>, val id: String, val place: Int)

    @Test fun `moves a book like the website`() = replay<Moved, List<String>>("vote-moved") { BookVote.movedTo(it.order, it.id, it.place) }

    @Serializable
    private data class Kept(val kept: List<String>?, val sent: List<String>, val books: List<String>)

    @Test fun `starts from the website's order`() = replay<Kept, List<String>>("vote-order") { BookVote.ballotOrder(it.kept, it.sent, it.books) }

    @Serializable
    private data class Won(val ballots: Int, val nominations: Int, val place: String?)

    @Serializable
    private data class WonWords(val title: String, val line: String)

    @Test fun `says what won like the website`() = replay<Won, WonWords>("vote-winner") { WonWords(BookVote.winnerTitle("Emma", it.ballots, it.place), BookVote.winnerLine(it.ballots, it.nominations, it.place)) }

    @Serializable
    private data class News(val closedAt: String?, val place: String?, val now: String)

    @Test fun `is news as long as on the website`() = replay<News, Boolean>("vote-news") { BookVote.winnerIsNews(it.closedAt?.let(Days::instant), it.place, Instant.parse(it.now)) }

    @Serializable
    private data class Points(val points: Int, val firsts: Int)

    @Test fun `counts like the website`() = replay<Points, String>("vote-points") { BookVote.pointsLine(it.points, it.firsts) }
    @Test fun `explains a tie like the website`() = replay<List<TiedBook>, String?>("vote-tie", BookVote::tieLine)

    @Serializable
    private data class Open(val status: String, val ballots: List<Map<String, String>>, val nominations: List<Nominated>)

    @Serializable
    private data class Tile(val line: String, val yourTurn: Boolean)

    @Test fun `says on its tile what the website says`() = replay<Open?, Tile>("club-vote-status") {
        val turn = it?.run { VoteTurn(status == "voting", if (status == "voting") ballots.isNotEmpty() else nominations.any { put -> !put.club }) }
        Tile(ClubWords.vote(turn), turn?.yours == true)
    }

    @Test fun `names the way there like the website`() = replay<String, String>("club-round-action") { ClubWords.roundAction(it == "voting") }

    @Serializable
    private data class Finished(val done: Int, val members: Int)

    @Test fun `says how many finished like the website`() = replay<Finished, String>("club-finished-count") { ClubBooks.finishedCount(it.done, it.members) }

    @Serializable
    private data class Next(val current: String?, val isAdmin: Boolean, val nominations: Int)

    @Serializable
    private data class NextWords(val title: String, val detail: String, val starts: String, val until: String)

    @Test fun `says what a winner waits for like the website`() = replay<Next, NextWords>("club-winner-waits") {
        val (title, detail) = ClubBooks.winnerRow("Hild", it.nominations, it.isAdmin, it.current)
        NextWords(title, detail, ClubBooks.startsWhen(it.current, "Nobody has finished it yet"), ClubBooks.waitsUntilStarted("Hild"))
    }

    @Serializable
    private data class Started(val startedAt: String?, val finishBy: String?, val today: String, val timeZone: String)

    @Test fun `says since when it's read like the website`() = replay<Started, String>("club-winner-started") { ClubBooks.startedLine(it.startedAt, it.finishBy, it.today, ZoneId.of(it.timeZone)) }
}
