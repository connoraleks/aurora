package live.bookworms.app.goals

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.GoalPace
import live.bookworms.rules.GoalUnit
import live.bookworms.rules.UpcomingGoal
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class GoalsPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply { stats = december }
    private val changes get() = service.asked.filter { it.startsWith("setYearGoal") || it.startsWith("saveDailyGoal") }
    private var backs = 0
    private val copies = copiesHere()
    private val turn = StateRestorationTester(page)

    private fun show() {
        val shelf = ShelfModel(service, copies, ME)
        val notes = Notes()
        val goals = Goals(service, shelf, MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes), notes)
        turn.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { GoalsPage(shelf, goals) { backs++ } } }
        }
    }

    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun appears(words: String) = until { page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    private fun goes(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun more(name: String) = called("More, $name")
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    private fun type(number: String) = page.onNode(hasSetTextAction()).performTextReplacement(number)
    private fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()

    // The year

    @Test fun `the year and every day, one under the other`() {
        show()
        appears("23 of 24 books in 2026")
        val tops = listOf("Goals", "This year", "Every day").map { heading(it).place().top }
        assertEquals(tops.sorted(), tops)
        page.onNodeWithText("2027 starts January 1").assertExists()
        page.onNode(hasText("67") and hasText("67 of 30 pages today") and hasText("Today's goal is done.")).assertExists()
        page.onNodeWithText("4 of 5 days this week").assertExists()
        page.onNode(hasContentDescription("Read on 6 of the last 7 days")).assertExists()
        page.everyTargetIsBigEnough()
    }

    @Test fun `outside December there's one year`() {
        service.stats = someStats
        show()
        appears("23 of 24 books in 2026")
        isGone("2027 starts January 1")
        called("Change your 2026 goal").performClick()
        appears("Reading goal")
        isGone("2026")
        page.onNodeWithText("Counts books marked finished this year. About 2 a month.").assertExists()
    }

    @Test fun `a goal for the year is set where there is none`() {
        service.stats = someStats.copy(yearGoal = null)
        show()
        appears("Pick a number of books, pages or hours for the year and we'll tell you if you're on pace.")
        button("Set a goal").performClick()
        appears("Books in 2026")
        // The number it suggests is as good as one you typed.
        button("Save").performClick()
        goes("Reading goal")
        assertEquals(listOf("setYearGoal 2026 12 books"), changes)
        appears("0 of 12 books in 2026")
    }

    @Test fun `it counts in pages or hours, and keeps what you left`() {
        show()
        appears("This year")
        called("Change your 2026 goal").performClick()
        appears("Books in 2026")
        type("30")
        button("Pages").performClick()
        appears("Pages in 2026")
        more("Pages in 2026").performClick()
        page.onNode(hasSetTextAction() and hasText("5,250")).assertExists()
        page.onNodeWithText("Counts pages you read, plus listening counted as the pages you heard. About 438 a month.").assertExists()
        button("Books").performClick()
        page.onNode(hasSetTextAction() and hasText("30")).assertExists()
        button("Hours").performClick()
        button("Save").performClick()
        goes("Reading goal")
        assertEquals(listOf("setYearGoal 2026 100 hours"), changes)
    }

    @Test fun `a goal is taken away`() {
        show()
        appears("This year")
        called("Change your 2026 goal").performClick()
        appears("Remove goal")
        button("Remove goal").performScrollTo().performClick()
        goes("Reading goal")
        assertEquals(listOf("setYearGoal 2026 null"), changes)
        // What's left to set is next year's.
        appears("Next year")
    }

    @Test fun `in December both years are in one sheet, and each keeps its number`() {
        show()
        appears("This year")
        called("Change your 2026 goal").performClick()
        appears("Books in 2026")
        type("25")
        button("2027").performClick()
        appears("Books in 2027")
        page.onNodeWithText("Starts January 1. About 1 a month.").assertExists()
        isGone("Remove goal")
        type("36")
        button("2026").performClick()
        page.onNode(hasSetTextAction() and hasText("25")).assertExists()
        button("Save").performClick()
        goes("Reading goal")
        assertEquals(listOf("setYearGoal 2026 25 books", "setYearGoal 2027 36 books"), changes)
        appears("2027 goal: 36 books")
        called("Change your 2027 goal").assertExists()
    }

    @Test fun `next year's button opens next year alone`() {
        show()
        appears("This year")
        button("Set your 2027 goal").performClick()
        appears("Books in 2027")
        isGone("2026")
        button("Save").performClick()
        goes("Reading goal")
        assertEquals(listOf("setYearGoal 2027 12 books"), changes)
    }

    @Test fun `in December without a goal it's about next year`() {
        service.stats = december.copy(yearGoal = null)
        show()
        appears("Next year")
        page.onNodeWithText("Pick a number of books, pages or hours for 2027. It starts January 1, and we'll tell you if you're on pace.").assertExists()
        button("Set a goal").performClick()
        appears("Books in 2027")
        button("Save").performClick()
        goes("Reading goal")
        appears("12 books in 2027")
        page.onNodeWithText("Your goal is set. It starts January 1.").assertExists()
        assertEquals(listOf("setYearGoal 2027 12 books"), changes)
    }

    @Test fun `without a number, or with too large a one, nothing can be saved`() {
        show()
        appears("This year")
        called("Change your 2026 goal").performClick()
        appears("Books in 2026")
        page.onNode(hasSetTextAction()).performTextClearance()
        button("Save").assertIsNotEnabled()
        page.onNodeWithText("Counts books marked finished this year.").assertExists()
        type("0")
        button("Save").assertIsNotEnabled()
        type("1001")
        button("Save").assertIsNotEnabled()
        page.onNodeWithText("Pick 1,000 or fewer.").assertExists()
        // Also while the other year is on, which says why.
        button("2027").performClick()
        appears("Books in 2027")
        button("Save").assertIsNotEnabled()
        page.onNodeWithText("Your 2026 goal needs a number from 1 to 1,000.").assertExists()
        assertTrue(changes.isEmpty())
    }

    @Test fun `what couldn't be saved says so in the sheet, and can be tried again`() {
        service.before = { if (it.startsWith("setYearGoal")) throw BackendError(500, "", "") }
        show()
        appears("This year")
        called("Change your 2026 goal").performClick()
        appears("Books in 2026")
        type("30")
        button("Save").performClick()
        appears("That didn't save. Try again.")
        page.onNode(hasSetTextAction() and hasText("30")).assertExists()
        service.before = {}
        button("Save").performClick()
        goes("Reading goal")
        appears("23 of 30 books in 2026")
    }

    @Test fun `what's typed stays while the phone turns`() {
        show()
        appears("This year")
        called("Change your 2026 goal").performClick()
        appears("Books in 2026")
        type("31")
        button("2027").performClick()
        appears("Books in 2027")
        turn.emulateSavedInstanceStateRestore()
        appears("Books in 2027")
        button("2026").performClick()
        page.onNode(hasSetTextAction() and hasText("31")).assertExists()
    }

    @Test fun `a goal in something this app doesn't know shows as it is`() {
        service.stats = someStats.copy(yearGoal = GoalPace(target = 40, finished = 3, percent = 7, delta = 0, status = "on-pace", perMonthNeeded = 1.0, daysLeft = 2, unit = "chapters"))
        show()
        appears("3 of 40 chapters in 2026")
        called("Change your 2026 goal").performClick()
        appears("Books in 2026")
        isGone("Remove goal")
    }

    // Every day

    @Test fun `what's left of today, and a week that's done`() {
        service.stats = someStats.copy(rings = december.rings.map { if (it.key == "today") it.copy(value = 29, closed = false, fraction = 0.9, caption = "29 of 30 pages") else it.copy(value = 5, closed = true, caption = "5 of 5 days") })
        show()
        appears("1 more page to go today.")
        page.onNode(hasText("Done")).assertExists()
    }

    @Test fun `a day kept by an older version says no wrong number`() {
        service.stats = someStats.copy(rings = someStats.rings.map { it.copy(value = 0, target = 0, closed = false, fraction = 0.5, caption = "15 of 30 pages") })
        show()
        appears("15 of 30 pages today")
        page.onNodeWithText("50%").assertExists()
        page.onNodeWithText("to go today", substring = true).assertDoesNotExist()
        page.onNode(hasContentDescription("Read on 6 of the last 7 days")).assertExists()
    }

    @Test fun `the day and the week are changed together`() {
        show()
        appears("Every day")
        called("Change your daily goal").performScrollTo().performClick()
        appears("Daily goal")
        more("Pages a day").performClick()
        page.onNodeWithText("Listening counts as the pages you heard: half of a 400-page audiobook is 200 pages.").assertExists()
        more("Reading days a week").performClick()
        page.onNodeWithText("The week ring closes when you read on that many days.").assertExists()
        page.everyTargetIsBigEnough()
        button("Save").performClick()
        goes("Daily goal")
        assertEquals(listOf("saveDailyGoal 25 null null 6"), changes)
    }

    @Test fun `a day counts minutes instead`() {
        show()
        appears("Every day")
        called("Change your daily goal").performScrollTo().performClick()
        appears("Pages a day")
        // A number of what it doesn't count is left out.
        more("Pages a day").performClick()
        button("Minutes").performClick()
        appears("Minutes a day")
        page.onNodeWithText("Counts the time you log with the reading timer or by hand, and audiobook listening.").assertExists()
        button("Save").performClick()
        goes("Daily goal")
        assertEquals(listOf("saveDailyGoal null minutes null null"), changes)
    }

    @Test fun `nothing changed is nothing to save`() {
        show()
        appears("Every day")
        called("Change your daily goal").performScrollTo().performClick()
        appears("Pages a day")
        button("Save").performClick()
        goes("Daily goal")
        assertTrue(changes.isEmpty())
    }

    // The page

    @Test fun `goals that can't be had say so, and can be asked for again`() {
        service.before = { if (it.startsWith("stats")) throw BackendError(503, "", "") }
        show()
        appears("Your goals couldn't load")
        service.before = {}
        button("Try again").performClick()
        appears("23 of 24 books in 2026")
    }

    @Test fun `goals from last time say so`() {
        runBlocking { copies.write(ME, "stats", ReadingStats.serializer(), december) }
        service.before = { if (it.startsWith("stats")) throw BackendError(503, "", "") }
        show()
        appears("23 of 24 books in 2026")
        appears("These may be out of date. Couldn't load your goals.")
    }

    @Test fun `it goes back`() {
        show()
        called("Back").performClick()
        assertEquals(1, backs)
    }

    @Test @Config(qualifiers = "w320dp-h600dp-xhdpi")
    fun `at the largest text on a small phone everything can still be pressed`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        appears("This year")
        page.everyTargetIsBigEnough()
        called("Change your 2026 goal").performScrollTo().performClick()
        appears("Books in 2026")
        page.everyTargetIsBigEnough()
    }
}

/** The end of a year whose next one has no goal yet, with what the rings stand at. */
internal val december = someStats.copy(
    upcomingGoal = UpcomingGoal(2027),
    rings = someStats.rings.map { if (it.key == "today") it.copy(value = 67, target = 30) else if (it.key == "week") it.copy(value = 4, target = 5) else it },
)
