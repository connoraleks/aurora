package live.bookworms.app.clubs

import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.RoundResult
import live.bookworms.app.data.VoteRound
import live.bookworms.app.data.Wish
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus

internal val HILD = SpaceBook("b-hild", "Hild", listOf("Nicola Griffith"))
internal val MATRIX = SpaceBook("b-matrix", "Matrix", listOf("Lauren Groff"))
internal val CIRCE = SpaceBook("b-circe", "Circe", listOf("Madeline Miller"))
internal val DUNE = SpaceBook("b-dune", "Dune", listOf("Frank Herbert"))

/**
 * Tidewater picks its next book: Ana put Hild forward and says why, Matrix came from the wishlists,
 * and you have Circe in it. Each may have two. When it's closed, Hild won, and waits. There was a round
 * before, which Emma won and the club has read since.
 */
fun FakeBackend.withVote(status: VoteStatus, ballot: List<String> = emptyList(), votesIn: Int = if (status == VoteStatus.Voting) ballot.size.coerceAtMost(1) + 1 else 0) = apply {
    withClubs()
    val books = listOf(
        Nomination("n-hild", HILD, somebody("ana"), "ana", pitch = "Long, but we have all winter"),
        Nomination("n-matrix", MATRIX, somebody("ana"), "ana", club = true, pitch = "On 2 wishlists"),
        Nomination("n-circe", CIRCE, you, ME),
    )
    val closed = status == VoteStatus.Closed
    votes = mapOf("tide" to listOf(
        RoundDetail(
            VoteRound("r-feb", "February pick", status, 2, if (closed) HILD.id else null, if (closed) "2026-12-30T18:00:00+00:00" else null), books, ballot, votesIn,
            if (closed) listOf(RoundResult("n-hild", 8, 2, 3, 2), RoundResult("n-circe", 6, 1, 3, 3), RoundResult("n-matrix", 4, 0, 3, 3)) else emptyList(),
        ),
        RoundDetail(VoteRound("r-old", "November pick", VoteStatus.Closed, 1, "b-Emma", "2026-11-01T18:00:00+00:00"), listOf(Nomination("n-emma", SpaceBook("b-Emma", "Emma", listOf("Jane Austen")), somebody("leo"), "leo")), results = emptyList()),
    ))
    votable = mapOf("tide" to listOf(Wish("k-dune", DUNE, listOf("ana", "leo")), Wish("k-persuasion", SpaceBook("b-orlando", "Orlando", listOf("Virginia Woolf")), listOf(ME))))
    if (closed) clubPages += "tide" to clubPages.getValue("tide").let { it.copy(books = it.books + ClubBook("cb-hild", HILD, current = false)) }
}
