package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.Club
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Nomination
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.VoteKey
import live.bookworms.rules.VoteStatus
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** A club picking its next book. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class VotePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        withVote(VoteStatus.Nominating)
        brought = mapOf("tide" to listOf(ME, "ana", "leo").map { BroughtList(it) })
        me = Me("Sam Reed", "sam")
    }

    private fun vote(name: String, until: String, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(VoteKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.press(name: String) = onNode(hasClickAction() and hasText(name)).performSemanticsAction(SemanticsActions.OnClick)
    private fun ComposeUiTest.until(name: String) = waitUntil(timeoutMillis = 5_000) { onAllNodes(hasText(name)).fetchSemanticsNodes().isNotEmpty() }

    @Test fun `while it nominates`() = vote("vote-nominating", "February pick")

    private fun votes(name: String, until: String, vararg sent: String, then: ComposeUiTest.() -> Unit = {}) {
        service.withVote(VoteStatus.Voting, sent.toList())
        service.votes = service.votes.mapValues { (_, all) -> all.map { if (it.round.id == "r-feb") it.copy(nominations = it.nominations + Nomination("n-dune", DUNE, club = true)) else it } }
        vote(name, until, then)
    }

    @Test fun `ranking them`() = votes("vote-ballot", "Cast my vote") {
        for ((title, place) in listOf("Circe" to 1, "Hild" to 2)) {
            // An order is kept on the phone, so the next size finds it there.
            val put = hasContentDescription("Put $title in place $place")
            if (onAllNodes(put).fetchSemanticsNodes().isNotEmpty()) onNode(put).performSemanticsAction(SemanticsActions.OnClick)
            until("Left out for now")
        }
    }

    @Test fun `once it's sent`() = votes("vote-sent", "Your vote is in", "n-circe", "n-hild", "n-dune", "n-matrix")

    private fun closed(change: (Club) -> Club = { it }) {
        service.withVote(VoteStatus.Closed, listOf("n-circe", "n-hild"))
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    @Test fun `what won, for who starts it`() {
        closed()
        vote("vote-winner", "Hild won")
    }

    @Test fun `what won, once it's read`() {
        closed { its -> its.copy(books = its.books.filter { !it.current }.map { it.copy(current = true, startedAt = "2026-12-31T09:00:00+00:00", finishBy = "2027-01-28") }) }
        vote("vote-winner-read", "You're all reading Hild")
    }

    @Test fun `the last one, under the next`() {
        closed()
        service.votes = service.votes.mapValues { (_, all) -> all.map { if (it.round.id == "r-feb") it.copy(round = it.round.copy(closedAt = "2026-12-01T18:00:00+00:00")) else it } }
        service.clubPages += "tide" to service.clubPages.getValue("tide").let { its -> its.copy(books = its.books.filter { it.current }) }
        vote("vote-last", "Start with 1 book")
    }

    @Test fun `on the club's page`() {
        closed()
        picture("club-winner", until = hasText("Hild won the vote")) {
            MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { clubs(); open(ClubKey("tide")) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
        }
    }

    @Test fun `with none open`() {
        service.votes = emptyMap()
        vote("vote-start", "Start with 1 book")
    }

    @Test fun `putting one forward`() = vote("vote-nominate", "Nominate a book") {
        press("Nominate a book")
        waitUntil(timeoutMillis = 5_000) { onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isNotEmpty() }
    }
}
