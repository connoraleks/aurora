package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.lifecycleScope
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import live.bookworms.app.clubs.YourQuestsModel
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.clubs.withQuests
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.League
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** The league's page: this week, last week, your duels and your clubs' quests. */
class LeaguePageTest : OnPeople() {
    private val league by lazy { LeagueStore(service, store, ME, notes, { ZoneOffset.UTC }) { time } }
    private val quests by lazy { YourQuestsModel(service, yourClubs) }
    private val leagueDoors = LeagueDoors(person = { opened += "person $it" }, book = { opened += "book $it" }, club = { opened += "club $it" }, challenge = { opened += "challenge" })
    private val broken = BackendError(500, "XX000", "no")
    private val none = "Challenge a friend to a week of reading, or race them through a book."

    private fun open(lastWeek: Boolean = false) = shows { LeaguePage(league, quests, store, ME, leagueDoors, lastWeek, { time }) { opened += "back" } }
    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun texts() = page.onAllNodes(SemanticsMatcher.keyIsDefined(SemanticsProperties.Text), useUnmergedTree = true).fetchSemanticsNodes().flatMap { it.config[SemanticsProperties.Text] }.map { it.text }
    private fun duel(what: String) = page.onAllNodes(hasClickAction() and hasContentDescription(what))

    // The league

    @Test fun `who hasn't joined reads what it is, and joins`() {
        service.withLeague().leagueJoined = false
        open()
        appears("A weekly league with your friends")
        assertTrue(has(hasText("Join to see how your week compares with friends who have joined too. They see your pages, days read and finishes for the week, and nothing else.")))
        assertFalse(has(hasText("Last week")) || has(hasText("Leave the league")) || has(hasText(League.RULES)))
        button("Join the league").press()
        appears("POINTS")
        assertEquals(1, service.asked.count { it == "joinLeague true" })
        button("Leave the league").press()
        appears("A weekly league with your friends")
    }

    @Test fun `joining that can't be saved says so, and a second tap does nothing`() {
        service.withLeague().leagueJoined = false
        open()
        appears("Join the league")
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("joinLeague")) { answer.await(); throw broken } }
        button("Join the league").press()
        page.waitForIdle()
        called("Join the league").assertIsNotEnabled()
        answer.complete(Unit)
        appears("That didn't save.")
        dialog("OK").press()
        button("Join the league").assertExists()
    }

    @Test fun `both rankings, you among them, and each leads to who it is`() {
        service.withLeague()
        open()
        appears("This week's league")
        assertTrue(has(hasText("Dec 28 – Jan 3")))
        for (line in listOf("1, Ana, 390 points, 340 pages · 1 finish · 3 days", "2, You, 120 points, 120 pages · 4 days", "3, Leo, 0 points, 0 pages · 0 days", "1, You, read on 4 of 7 days", "2, Ana, read on 3 of 7 days", "3, Leo, read on 0 of 7 days")) called(line).assertExists()
        called("1, Ana, 390 points, 340 pages · 1 finish · 3 days").press()
        called("3, Leo, read on 0 of 7 days").press()
        assertEquals(listOf("person ana_reads", "person leo_reads"), opened)
        assertTrue(has(hasText(League.RULES)))
        assertFalse("there are others", has(says("Just you so far")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `on your own it says how friends get there`() {
        service.withLeague().friendIds = emptyList()
        open()
        appears("Just you so far. Friends join from this page or from Settings, and show up here as soon as they do.")
    }

    @Test fun `last week has who came first, and stays when the phone turns`() {
        service.withLeague()
        open()
        appears("This week's league")
        button("Last week").press()
        appears("Week of Dec 21 – 27")
        assertTrue(has(hasText("Last week")) && has(hasText("Dec 21 – 27")))
        for (line in listOf("1st: You, 640 points", "2nd: Leo, 200 points", "3rd: Ana, 35 points")) called(line).assertExists()
        assertFalse("you're among them", has(says("You came")))
        called("2nd: Leo, 200 points").press()
        assertEquals(listOf("person leo_reads"), opened)
        turn.emulateSavedInstanceStateRestore()
        appears("Week of Dec 21 – 27")
        button("This week").press()
        appears("This week's league")
        assertFalse(has(says("Week of")))
    }

    @Test fun `opened at last week, and you came fourth`() {
        service.withLeague()
        service.friendIds = listOf("ana", "leo", "priya")
        service.leagues = mapOf(0 to service.leagues.getValue(0), 1 to listOf(service.week("ana", 300, 1), service.week("leo", 200, 2), service.week("priya", 130, 3), service.week(ME, 120, 4)))
        open(lastWeek = true)
        appears("You came 4th with 120 points.")
    }

    @Test fun `third is among the winners`() {
        service.withLeague()
        service.leagues = service.leagues + (1 to listOf(service.week("ana", 300, 1), service.week("leo", 200, 2), service.week(ME, 120, 3)))
        open(lastWeek = true)
        appears("3rd: You, 120 points")
        assertFalse(has(says("You came")))
    }

    @Test fun `a week nobody read has no winners`() {
        service.withLeague()
        service.leagues = service.leagues + (1 to listOf(service.week(ME, 0, 1), service.week("ana", 0, 1)))
        open(lastWeek = true)
        appears("1, You, 0 points")
        assertFalse(has(says("1st:")) || has(says("Week of")))
    }

    @Test fun `what can't be asked says so, and never that there's nothing`() {
        service.withLeague()
        service.before = { if (it.startsWith("league") || it == "duels") throw lost }
        open()
        appears("You're not connected. Connect to see the league.")
        appears("You're not connected. Connect to see your duels.")
        assertFalse(has(says("No duels yet")) || has(says("A weekly league with your friends")) || has(hasText("Leave the league")))
        service.before = {}
        page.onAllNodes(hasText("Try again")).onFirst().press()
        appears("POINTS")
        appears("RUNNING")
        fails("league", lost)
        button("Last week").press()
        appears("You're not connected. Connect to see last week.")
    }

    @Test fun `what's known stays when it can't be asked again`() {
        service.withLeague()
        open()
        appears("POINTS")
        service.before = { if (it.startsWith("league") || it == "duels") throw broken }
        later { league.load(force = true) }
        appears("These may be out of date. Couldn't load the league.")
        appears("These may be out of date. Couldn't load your duels.")
        assertTrue(has(hasText("POINTS")) && has(hasText("RUNNING")))
    }

    // Duels

    @Test fun `each duel with its score and what you can do`() {
        service.withLeague()
        open()
        appears("INVITATIONS")
        val all = texts()
        assertTrue("$all", all.containsAll(listOf("Most days read in two weeks with Ana", "Ana challenged you", "First to finish ${SALT.title} with Leo", "You're ahead", "Most pages in a week with Ana", "You won", "INVITATIONS", "RUNNING", "RECENT RESULTS")))
        for (score in listOf("You: 62%", "Leo: 40%", "You: 410 pages", "Ana: 300 pages")) assertTrue(score, has(hasContentDescription(score)))
        assertFalse("nothing to count yet", has(hasContentDescription("You: 0 days")))
        duel("Open ${SALT.title}").onFirst().press()
        page.onAllNodes(hasClickAction() and hasContentDescription("Leo Park")).onFirst().press()
        assertEquals(listOf("book ${SALT.id}", "person leo_reads"), opened)
        duel("Accept Ana's challenge").onFirst().press()
        goes("INVITATIONS")
        appears("You: 0 days")
        duel("Call off the race with Leo").onFirst().press()
        goes("First to finish")
        assertEquals(listOf("answerDuel d-asks true", "cancelDuel d-race"), service.asked.filter { "Duel" in it })
    }

    @Test fun `not now takes it away, and so does taking yours back`() {
        service.withLeague().duels = listOf(service.duel("d-asks", "ana", status = DuelStatus.Pending, mine = null, theirs = null, byThem = true), service.duel("d-mine", "leo", status = DuelStatus.Pending, mine = null, theirs = null))
        open()
        appears("Waiting for Leo to answer")
        duel("Turn down Ana's challenge").onFirst().press()
        goes("INVITATIONS")
        duel("Take back your challenge to Leo").onFirst().press()
        appears("No duels yet")
        assertEquals(listOf("answerDuel d-asks false", "cancelDuel d-mine"), service.asked.filter { "Duel" in it })
    }

    @Test fun `one that's settled meanwhile says so and shows how it is`() {
        service.withLeague()
        open()
        appears("INVITATIONS")
        service.duels = service.duels.filter { it.duel.id != "d-asks" }
        duel("Accept Ana's challenge").onFirst().press()
        appears("That invitation is no longer open.")
        dialog("OK").press()
        goes("INVITATIONS")
    }

    @Test fun `a book they keep to themselves has no bar`() {
        service.withLeague().duels = listOf(service.duel("d", "leo", DuelMetric.Finish, mine = 62.0, theirs = null))
        open()
        appears("Leo keeps this book private")
        assertTrue(has(hasContentDescription("Leo: Private")))
    }

    @Test fun `a race on a book that's gone goes on without the way to it`() {
        service.withLeague().duels = listOf(service.duel("d", "leo", DuelMetric.Finish).copy(book = null))
        open()
        appears("First to finish the book with Leo")
        assertFalse(has(says("Open the book")))
        assertTrue(has(hasContentDescription("Call off the race with Leo")))
    }

    @Test fun `no duels yet, with somebody to challenge and without`() {
        service.withLeague().duels = emptyList()
        open()
        appears("No duels yet")
        appears(none)
        page.onAllNodes(hasText("Challenge a friend") and hasClickAction()).onFirst().press()
        assertEquals(listOf("challenge"), opened)
    }

    @Test fun `without a friend there's nobody to challenge`() {
        service.withLeague().duels = emptyList()
        service.friendIds = emptyList()
        open()
        appears("Add a friend first, then you can challenge them here.")
        assertFalse(has(hasText("Challenge a friend")))
    }

    // Quests, and the whole page

    @Test fun `your clubs' quests lead to the club`() {
        service.withClubs().withQuests()
        service.withLeague()
        open()
        appears("Your clubs' quests")
        button("TIDEWATER").press()
        assertEquals(listOf("club tide"), opened)
        assertFalse("its name says whose they are", has(hasText("Club quests")))
    }

    @Config(qualifiers = "w320dp-h3200dp-xhdpi", fontScale = 2f)
    @Test fun `the largest text on the smallest phone`() {
        service.withLeague()
        service.people = service.people.map { if (it.person.id == "ana") it.copy(person = it.person.copy(displayName = "Anastasia-Wilhelmina Reyes de la Torre")) else it }
        service.leagues = mapOf(0 to listOf(service.week("ana", 12390, 1, finishes = 11, days = 7), service.week(ME, 120, 2)))
        service.duels = listOf(service.duel("d", "ana", DuelMetric.Finish))
        open()
        appears("POINTS")
        page.everyTargetIsBigEnough()
    }
}
