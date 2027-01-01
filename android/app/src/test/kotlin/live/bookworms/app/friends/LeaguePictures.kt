package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.clubs.UNDERWAY
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.Someone
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.search.people
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.LeagueKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.Person
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The weekly league, duels of every kind, and what the clubs read toward. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class LeaguePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withClubs().withLeague().apply {
        me = Me("Sam Reed", "sam")
        val priya = Person("priya", "priya_reads", "Priyadarshini Venkataraghavan-Montgomery")
        people = people.filter { it.person.id != priya.id } + Someone(priya)
        friendIds = friendIds + priya.id
        quests = mapOf("tide" to UNDERWAY)
        leagues = leagues + (0 to listOf(week("priya", 12_480, 1, finishes = 3, days = 7), week("ana", 390, 2, finishes = 1, days = 3, daysRank = 3), week(ME, 120, 3, days = 4, daysRank = 2), week("leo", 0, 4, days = 0)))
        duels = duels + listOf(
            duel("d-mine", "leo", DuelMetric.Pages, DuelStatus.Pending, null, null),
            duel("d-pages", "priya", DuelMetric.Pages, mine = 412.0, theirs = 1_260.0),
            duel("d-tie", "leo", DuelMetric.Days, DuelStatus.Finished, mine = 5.0, theirs = 5.0),
            duel("d-hidden", "ana", DuelMetric.Finish, mine = 62.0, theirs = null),
        )
    }

    private fun league(name: String, until: String = "This week's league", last: Boolean = false, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(until), then = then) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { friends(); open(LeagueKey(last)) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }

    private fun ComposeUiTest.comes(words: String) = waitUntil(timeoutMillis = 5_000) { waitForIdle(); onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }

    @Test fun `this week's`() = league("league")

    @Test fun `and last week's`() = league("league-last", "Last week", last = true)

    @Test fun `your duels`() = league("league-duels") { onNode(hasText("RECENT RESULTS")).performScrollTo() }

    @Test fun `and those that are over, and your clubs' quests`() = league("league-end") {
        comes("Read 1,200 pages together in December")
        onNode(hasText("Everyone past halfway in The Salt Road by the meeting")).performScrollTo()
    }

    @Test fun `before you've joined`() {
        service.leagueJoined = false
        service.duels = emptyList()
        league("league-out", "Join the league")
    }

    @Test fun `challenging a friend`() = league("league-challenge", "Duels") {
        onNode(hasClickAction() and hasText("Challenge a friend")).performSemanticsAction(SemanticsActions.OnClick)
        comes("Send challenge")
    }

    @Test fun `the way there`() = picture("social-league", until = hasText("League · 3rd of 4 this week")) {
        MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), Places().apply { friends() }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }
}
