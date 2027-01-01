package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import live.bookworms.app.data.GoalRow
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.ClubGoal.Kind
import org.junit.Assert.assertEquals
import org.junit.Test
import org.robolectric.annotation.Config

/** Where bookworms.live/goal leads: each of your clubs' goals, the one club's, or the ways to one. */
class ClubGoalsPageTest : OnGoal() {
    private val goals by lazy { ClubGoalsModel(service, yourClubs) }

    private fun all(vararg rows: GoalRow = arrayOf(SIXTY), day: String = "2026-07-01", prepare: () -> Unit = {}) {
        service.withGoal(*rows)
        on(day)
        prepare()
        inRoom { ClubGoalsPage(goals, { opened += "your goal" }, clubDoors, { time }, { opened += "back" }) { id, back -> ClubGoalPage(model, club, ME, clubDoors, back).also { assertEquals("tide", id) } } }
        page.waitForIdle()
    }

    private fun only(vararg ids: String) { service.clubs = service.clubs.filter { it.id in ids } }
    private fun card(club: String) = page.onNode(hasClickAction() and hasText(club))
    private fun words(club: String) = card(club).fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text }

    @Test fun `in several clubs, each with its goal`() {
        all()
        appears("Read 2026 together")
        appears("Pick a club to see its goal.")
        assertEquals(listOf("Tidewater", "60 books together in 2026", "18 of 60 books"), words("Tidewater"))
        assertEquals("you don't run that one", listOf("Quiet Pages", "No goal yet"), words("Quiet Pages"))
        card("Tidewater").press()
        assertEquals(listOf("goal of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `who runs a club without one is asked to set it`() {
        all { service.goals = emptyMap() }
        appears("No goal yet. Set one.")
        assertEquals(listOf("Tidewater", "No goal yet. Set one."), words("Tidewater"))
    }

    @Test fun `in one club, its goal`() {
        all { only("tide") }
        appears("2026 club goal")
        appears("18 of 60 books")
        button("TIDEWATER").press()
        assertEquals(listOf("club tide"), opened)
    }

    @Test fun `in no club, your own goal or a club's`() {
        all(day = "2026-12-20") { only() }
        appears("How much will you read in 2027?")
        appears("Pick a number of books, pages or hours. Every format counts.")
        button("Set my goal").press()
        appears("What members read adds up to one number. Start a club or join one, then set it from the club page.")
        button("Start or join a club").press()
        assertEquals(listOf("your goal", "clubs"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a club that couldn't be asked says nothing of a goal`() {
        all { fails("clubGoal tide", broken) }
        appears("Couldn't load these goals.")
        assertEquals(listOf("Tidewater"), words("Tidewater"))
        assertEquals(listOf("Quiet Pages", "No goal yet"), words("Quiet Pages"))
        service.before = {}
        later { goals.load() }
        appears("18 of 60 books")
        without("Couldn't load")
        fails("clubGoal", lost)
        later { goals.load() }
        appears("You're not connected.")
        assertEquals("what it had stays", listOf("Tidewater", "60 books together in 2026", "18 of 60 books"), words("Tidewater"))
    }

    @Test fun `nobody can say which clubs you're in`() {
        all { fails("", lost) }
        appears("You're not connected. Connect to see your clubs.")
        without("How much will you read")
        service.before = {}
        button("Try again").press()
        appears("18 of 60 books")
    }

    @Test fun `without a connection your clubs from last time are there`() {
        all { later { yourClubs.load() }; fails("", lost) }
        appears("Read 2026 together")
        appears("You're not connected.")
        assertEquals(listOf("Quiet Pages"), words("Quiet Pages"))
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `fits the largest text on a narrow phone`() {
        all(GoalRow(2026, ClubGoal.Goal(Kind.Pages, 5_000_000, 4_999_999, 2026), 4))
        appears("4,999,999 of 5,000,000 pages")
        page.everyTargetIsBigEnough()
    }
}
