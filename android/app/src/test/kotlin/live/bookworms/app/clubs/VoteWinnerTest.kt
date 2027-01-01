package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.performScrollTo
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.Club
import live.bookworms.app.data.ME
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.RoundResult
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** What a club voted for, as long as that's news, and after. */
class VoteWinnerTest : OnVote() {
    private fun won(role: ClubRole = ClubRole.Owner, ballot: List<String> = listOf("n-circe", "n-hild"), last: (RoundDetail) -> RoundDetail = { it }) {
        service.withVote(VoteStatus.Closed, ballot)
        role(role)
        service.votes += "tide" to service.votes.getValue("tide").let { listOf(last(it.first())) + it.drop(1) }
        open()
    }

    private fun club(change: (Club) -> Club) { service.clubPages += "tide" to change(service.clubPages.getValue("tide")) }
    private fun reads(title: String) = club { its -> its.copy(books = its.books.map { it.copy(current = it.book.title == title, startedAt = "2026-12-31T09:00:00+00:00") }.filter { it.current }) }
    private fun all(vararg words: String) { for (one in words) assertTrue(one, has(says(one))) }
    private fun none(vararg words: String) { for (one in words) assertFalse(one, has(says(one))) }
    private fun top(words: String) = page.onNode(says(words)).fetchSemanticsNode().positionInRoot.y

    @Test fun `it leads the page while it waits, and who runs the club starts it here`() {
        won()
        appears("Hild won")
        all("February pick. 3 people voted.", "You're still reading The Salt Road", "Nobody has finished it yet", "Hild waits in Up next until you start it.", "How the vote went")
        none("Last round", "It's up next")
        // Another one can be started all the same, and that's under it.
        assertTrue(top("Hild won") < top("Start a round"))
        page.everyTargetIsBigEnough()
        button("Start Hild").press()
        appears("Start Hild now?")
        none("Hild waits in Up next until you start it.")
        assertEquals(emptyList<String>(), asked("startClubBook"))
        button("Start Hild").press()
        appears("You're all reading Hild")
        assertEquals(listOf("startClubBook cb-hild 2027-01-28"), asked("startClubBook"))
        all("Started today. Finish by January 28.")
        none("Start Hild now?", "You're still reading")
    }

    @Test fun `not yet, and it's only asked once`() {
        won()
        button("Start Hild").press()
        button("Not yet").press()
        appears("Hild waits in Up next until you start it.")
        val held = CompletableDeferred<Unit>()
        button("Start Hild").press()
        appears("Start Hild now?")
        service.before = { if (it.startsWith("startClubBook")) held.await() }
        val twice = button("Start Hild").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread {
            twice()
            twice()
        }
        until { asked("startClubBook").isNotEmpty() }
        held.complete(Unit)
        appears("You're all reading Hild")
        assertEquals(1, asked("startClubBook").size)
    }

    @Test fun `when it couldn't be started the question stays`() {
        won()
        button("Start Hild").press()
        fails("startClubBook", broken)
        button("Start Hild").press()
        appears("Couldn't start that book.")
        dialog("OK").press()
        all("Start Hild now?")
    }

    @Test fun `a member reads what it waits for`() {
        service.withClubs()
        won(ClubRole.Member)
        appears("It's up next")
        service.places = mapOf("cb-salt" to listOf(ClubPlace(ME, 41.0), ClubPlace("ana", 100.0, finished = true)))
        later { model.load() }
        appears("An admin starts it when the club is done with The Salt Road. 1 of 4 has finished it.")
        none("Start Hild", "You're still reading")
        button("Get a copy").press()
        assertEquals("book b-hild", opened.last())
    }

    @Test fun `what nobody could say about who finished isn't said`() {
        fails("clubPlaces", broken)
        won(ClubRole.Member)
        appears("An admin starts it when the club is done with The Salt Road.")
        none("finished it")
    }

    @Test fun `once the club reads it, its discussion and your own reading are a tap away`() {
        service.withVote(VoteStatus.Closed)
        won()
        reads("Hild")
        later { model.load() }
        appears("You're all reading Hild")
        none("Start Hild", "waits in Up next", "February pick. ")
        button("Discussion").press()
        assertEquals("talk of tide about cb-hild", opened.last())
        button("Start reading").press()
        assertEquals("read b-hild", opened.last())
    }

    @Test fun `its cover opens it, and one taken off the club's books still won`() {
        won()
        club { it.copy(books = it.books.filter { one -> one.current }) }
        later { model.load() }
        until { !has(says("waits in Up next")) }
        all("Hild won", "February pick. 3 people voted.", "How the vote went")
        none("Start Hild")
        called("Hild").press()
        assertEquals("book b-hild", opened.last())
    }

    @Test fun `how the vote went, each with its points`() {
        won()
        appears("How the vote went")
        all("8 points, 2 first places", "6 points, 1 first place", "4 points", "3 ballots. Ranked choice: with N books, a 1st place is worth N points, 2nd N−1, and so on.")
        none("tied on points")
        // The panel over it says who won.
        page.onNode(says("8 points") and says("Winner")).assertDoesNotExist()
        assertTrue(top("8 points") < top("6 points") && top("6 points") < top("4 points"))
    }

    @Test fun `a tie is explained`() {
        won { it.copy(results = listOf(RoundResult("n-hild", 7, 1, 3, 2), RoundResult("n-circe", 7, 1, 3, 3), RoundResult("n-matrix", 4, 1, 3, 3))) }
        appears("Hild and Circe tied on points. Hild won because nobody ranked it lower than 2nd.")
    }

    @Test fun `a tie with a book that doesn't show isn't explained`() {
        won { it.copy(nominations = it.nominations.filter { one -> one.id != "n-circe" }, results = listOf(RoundResult("n-hild", 7, 1, 3, 2), RoundResult("n-circe", 7, 1, 3, 3), RoundResult("n-matrix", 4, 1, 3, 3))) }
        appears("7 points")
        assertFalse(has(says("tied on points")))
    }

    @Test fun `the only book was chosen without a vote`() {
        won { it.copy(nominations = it.nominations.take(1), results = emptyList()) }
        appears("Hild is next")
        all("February pick. Chosen without a vote.")
        none("How the vote went", "ballot")
    }

    @Test fun `the two steps before it are still there to look at`() {
        won()
        called("Step 1, Nominate").press()
        appears("The vote was between these 3 books.")
        all("Nominated by Ana Reyes")
        none("Hild won", "Remove")
        called("Step 2, Vote").press()
        appears("Circe was your first pick.")
        assertTrue(has(hasContentDescription("2. Hild")))
        called("Step 3, Winner").press()
        appears("Hild won")
    }

    @Test fun `who didn't vote reads that`() {
        won(ballot = emptyList())
        called("Step 2, Vote").press()
        appears("You didn't vote in this round.")
    }

    @Test fun `after a week it's the last round, under the next one`() {
        won { it.copy(round = it.round.copy(closedAt = "2026-12-20T18:00:00+00:00")) }
        reads("Hild")
        later { model.load() }
        appears("Last round: February pick")
        all("3 people voted. The club is reading it now.", "Winner", "8 points, 2 first places")
        none("You're all reading Hild", "How the vote went")
        assertTrue(top("Start a round") < top("Last round: February pick"))
    }

    @Test fun `as long as it waits it stays news`() {
        won { it.copy(round = it.round.copy(closedAt = "2026-11-20T18:00:00+00:00")) }
        appears("Hild won")
        none("Last round")
    }

    @Test fun `while the next round is open the last one is under it`() {
        won()
        service.votes += "tide" to service.votes.getValue("tide").let { all -> listOf(all.first().copy(round = all.first().round.copy(id = "r-mar", title = "March pick", status = VoteStatus.Voting, winner = null, closedAt = null), results = emptyList(), ballot = emptyList())) + all }
        later { model.load() }
        appears("March pick")
        all("Last round: February pick", "3 people voted. It's in the club's Up next.")
        none("Hild won")
        assertTrue(top("March pick") < top("Last round: February pick"))
    }

    @Test fun `a round nobody voted in`() {
        won { it.copy(round = it.round.copy(winner = null), results = emptyList()) }
        appears("Last round: February pick")
        all("No votes were cast.")
    }

    @Test fun `the last one that had no ballots shows its book`() {
        won { it.copy(round = it.round.copy(closedAt = "2026-12-20T18:00:00+00:00"), nominations = it.nominations.take(1), results = emptyList()) }
        club { it.copy(books = it.books.filter { one -> one.current }) }
        later { model.load() }
        appears("Last round: February pick")
        all("Chosen without a vote.")
        button("Hild").press()
        assertEquals("book b-hild", opened.last())
    }

    @Test fun `a winner whose nomination is gone says what it knows`() {
        won { it.copy(nominations = it.nominations.filter { one -> one.book.title != "Hild" }) }
        appears("Last round: February pick")
        all("3 people voted.", "6 points, 1 first place")
        none("No votes were cast.", "8 points")
    }

    @Test @Config(qualifiers = "w411dp-h400dp-xhdpi") fun `closing the vote brings up the winner, from its top`() {
        open(VoteStatus.Voting, listOf("n-circe"))
        appears("Your vote is in")
        button("Close voting").performScrollTo()
        assertTrue(top("Your vote is in") < 0)
        button("Close voting").press()
        dialog("Close voting").press()
        appears("Circe won")
        until { top("Circe won") > 0 }
    }

    @Test fun `a club of thirty has no piece for each`() {
        won()
        fun pieces() = page.onAllNodes(SemanticsMatcher.expectValue(SemanticsProperties.TestTag, "pieces"), useUnmergedTree = true).fetchSemanticsNodes().size
        appears("You're still reading The Salt Road")
        assertEquals(1, pieces())
        club { its -> its.copy(members = its.members + List(30) { its.members.last().copy(userId = "more-$it") }) }
        later { model.load() }
        until { pieces() == 0 }
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h600dp-xhdpi") fun `at the largest text on a small phone it's all still there`() {
        won { it.copy(nominations = it.nominations.map { one -> if (one.book.title == "Hild") Nomination(one.id, one.book, one.by, one.byId) else one }) }
        appears("Hild won")
        all("You're still reading The Salt Road", "Hild waits in Up next until you start it.", "8 points, 2 first places")
        page.everyTargetIsBigEnough()
    }

}
