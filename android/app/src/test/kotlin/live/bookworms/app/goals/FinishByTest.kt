package live.bookworms.app.goals

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats
import live.bookworms.rules.DailyAverage
import live.bookworms.rules.FinishGoal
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
class FinishByTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        books = listOf(
            row("Emma", "want_to_read", id = "e"), row("Piranesi", percent = 41.0, id = "p").copy(totalPages = 272), row("Dracula", percent = 10.0, id = "d").copy(totalPages = 400),
            row("Walden", "finished", 100.0, id = "w"), row("Ulysses", "did_not_finish", 12.0, id = "u"),
        )
        stats = someStats.copy(dailyAverage = DailyAverage(pages = 21, minutes = 12), finishGoals = listOf(goal("p", "2027-01-07"), FinishGoal("d", "book-d", "2027-01-14", club = FinishGoal.Club("k", "Early Birds"))))
    }
    private val changes get() = service.asked.filter { "FinishBy" in it }
    private val opened = mutableListOf<String>()
    private val copies = copiesHere()
    private val turn = StateRestorationTester(page)

    private fun show() {
        val shelf = ShelfModel(service, copies, ME)
        val notes = Notes()
        val goals = Goals(service, shelf, MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes), notes)
        turn.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { GoalsPage(shelf, goals, opened::add) {} } }
        }
    }

    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun appears(words: String) = until { page.onAllNodes(hasText(words, substring = true)).fetchSemanticsNodes().isNotEmpty() }
    private fun goes(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun called(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun isGone(words: String) = page.onNodeWithText(words).assertDoesNotExist()
    private fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()

    private fun goal(id: String, day: String, remind: Boolean = false) = FinishGoal(id, "book-$id", day, remind)
    private fun reminder() = page.onNode(isToggleable() and hasText("Remind me if I fall behind"))
    private fun row(title: String) = page.onNode(hasClickAction() and hasText(title) and hasText("a day gets you there", substring = true))

    /** Picks a day in the phone's calendar, such as "January 9, 2027". */
    private fun pickDay(day: String) {
        page.onNode(hasClickAction() and hasText(day, substring = true)).performClick()
        button("Set").performClick()
        goes("Set")
    }

    // The card

    @Test fun `each book with a day says how much to read to get there`() {
        show()
        appears("By January 7")
        page.onNode(hasClickAction() and hasText("Piranesi") and hasText("By January 7") and hasText("16 pages a day gets you there")).assertExists()
        // A club's day says whose it is, and you can have one of your own.
        page.onNode(hasClickAction() and hasText("Dracula") and hasText("For Early Birds, January 14") and hasText("22 pages a day gets you there")).assertExists()
        called("Change the date for Piranesi").assertExists()
        called("Pick your own date for Dracula").assertExists()
        assertEquals(listOf("Every day", "Finish by"), listOf("Every day", "Finish by").sortedBy { heading(it).place().top })
        page.everyTargetIsBigEnough()
        row("Piranesi").performScrollTo().performClick()
        assertEquals(listOf("book-p"), opened)
    }

    @Test fun `a day that has passed asks for a new one`() {
        service.stats = service.stats.copy(finishGoals = listOf(goal("p", "2026-12-20")))
        show()
        appears("That day has passed. Pick a new one.")
        called("Change the date for Piranesi").performScrollTo().performClick()
        // Two weeks out, where the calendar can show it.
        appears("Finish by a date")
        called("Finish by: Jan 12, 2027").assertExists()
    }

    @Test fun `a book finished meanwhile is left out`() {
        service.stats = service.stats.copy(finishGoals = listOf(goal("w", "2027-01-07"), goal("not here", "2027-01-07")))
        show()
        appears("Pick a day for a book and see how much to read each day to get there.")
        assertEquals(0, page.onAllNodes(hasText("Walden")).fetchSemanticsNodes().size)
    }

    @Test fun `without a book there's nothing to pick`() {
        service.books = service.books.filter { it.id == "w" }
        service.stats = service.stats.copy(finishGoals = emptyList())
        show()
        appears("Add a book to your library, then pick a day to finish it by.")
        isGone("Pick a book")
    }

    @Test fun `books that can't be had say so`() {
        runBlocking { copies.write(ME, "stats", ReadingStats.serializer(), service.stats) }
        service.before = { if (it == "library") throw BackendError(503, "", "") }
        show()
        appears("Your books couldn't load")
        isGone("Add a book to your library, then pick a day to finish it by.")
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("By January 7")
    }

    // Picking a book

    @Test fun `a book gets a day`() {
        service.private = setOf("e")
        show()
        appears("By January 7")
        button("Pick a book").performScrollTo().performClick()
        appears("Emma")
        // One with a day of yours isn't offered, what you're reading comes first, and it's yours alone, so a private one is there too.
        val offered = page.onAllNodes(hasClickAction() and hasContentDescription("Ana Writer", substring = true)).fetchSemanticsNodes().map { it.config[SemanticsProperties.ContentDescription].single() }
        assertEquals(listOf("Dracula, Ana Writer", "Emma, Ana Writer"), offered)
        called("Emma, Ana Writer").performClick()
        appears("Finish by a date")
        page.onNodeWithText("7% a day").assertExists()
        reminder().assertIsOn()
        isGone("Remove the date")
        called("Finish by: Jan 12, 2027").performClick()
        pickDay("January 17, 2027")
        page.onNodeWithText("5% a day").assertExists()
        page.everyTargetIsBigEnough()
        button("Save").performClick()
        goes("Finish by a date")
        assertEquals(listOf("setFinishBy e 2027-01-17 true"), changes)
        appears("By January 17")
    }

    @Test fun `picking no book opens nothing`() {
        show()
        appears("By January 7")
        button("Pick a book").performScrollTo().performClick()
        appears("Emma")
        called("Cancel").performClick()
        until { page.onAllNodes(hasSetTextAction()).fetchSemanticsNodes().isEmpty() }
        isGone("Finish by a date")
    }

    // The sheet

    @Test fun `your own day is changed`() {
        show()
        appears("By January 7")
        called("Change the date for Piranesi").performScrollTo().performClick()
        appears("Finish by a date")
        page.onNode(hasText("16 pages a day") and hasText("You read about 21 pages a day now, so this fits.")).assertExists()
        reminder().assertIsOff()
        page.onNodeWithText("For now the reminder goes to bookworms.live and the iPhone app, not to this phone.", substring = true).assertExists()
        called("Finish by: Jan 7, 2027").performClick()
        pickDay("January 1, 2027")
        page.onNode(hasText("40 pages a day") and hasText("You read about 21 pages a day now. At that pace you'd finish by January 5.")).assertExists()
        reminder().performClick()
        button("Save").performClick()
        goes("Finish by a date")
        assertEquals(listOf("setFinishBy p 2027-01-01 true"), changes)
        appears("40 pages a day gets you there")
    }

    @Test fun `no day before today, and none more than a year out`() {
        show()
        appears("By January 7")
        called("Change the date for Piranesi").performScrollTo().performClick()
        appears("Finish by a date")
        called("Finish by: Jan 7, 2027").performClick()
        page.waitForIdle()
        page.onNodeWithContentDescription("Change to previous month").performClick()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText("December 28, 2026", substring = true)).assertIsNotEnabled()
        page.onNode(hasClickAction() and hasText("December 29, 2026", substring = true)).assertIsEnabled()
    }

    @Test fun `the day is taken away`() {
        show()
        appears("By January 7")
        called("Change the date for Piranesi").performScrollTo().performClick()
        appears("Remove the date")
        button("Remove the date").performScrollTo().performClick()
        goes("Finish by a date")
        assertEquals(listOf("removeFinishBy p"), changes)
        goes("Piranesi")
    }

    @Test fun `a club's day is where yours starts from scratch`() {
        show()
        appears("By January 7")
        called("Pick your own date for Dracula").performScrollTo().performClick()
        appears("Finish by a date")
        called("Finish by: Jan 12, 2027").assertExists()
        reminder().assertIsOn()
        isGone("Remove the date")
    }

    @Test fun `a day that didn't save stays in the sheet`() {
        service.before = { if (it.startsWith("setFinishBy")) throw BackendError(null, "offline", "") }
        show()
        appears("By January 7")
        called("Change the date for Piranesi").performScrollTo().performClick()
        appears("Finish by a date")
        reminder().performClick()
        button("Save").performClick()
        appears(BookActions.OFFLINE)
        reminder().assertIsOn()
        service.before = {}
        button("Save").performClick()
        goes("Finish by a date")
        assertTrue(service.stats.finishGoals.first { it.userBookId == "p" }.remind)
    }

    @Test fun `a book that left your library says so in the sheet`() {
        show()
        appears("By January 7")
        called("Change the date for Piranesi").performScrollTo().performClick()
        appears("Finish by a date")
        service.books = service.books.filter { it.id != "p" }
        button("Save").performClick()
        appears(BookActions.GONE)
        called("Cancel").performClick()
        goes("Finish by a date")
        isGone("Piranesi")
    }

    @Test fun `turning the phone keeps the day you picked`() {
        show()
        appears("By January 7")
        called("Change the date for Piranesi").performScrollTo().performClick()
        appears("Finish by a date")
        called("Finish by: Jan 7, 2027").performClick()
        pickDay("January 2, 2027")
        turn.emulateSavedInstanceStateRestore()
        appears("Finish by a date")
        called("Finish by: Jan 2, 2027").assertExists()
    }

    @Test @Config(qualifiers = "w320dp-h600dp-xhdpi")
    fun `at the largest text on a small phone everything can still be pressed`() {
        RuntimeEnvironment.setFontScale(2f)
        show()
        appears("By January 7")
        page.everyTargetIsBigEnough()
        called("Change the date for Piranesi").performScrollTo().performClick()
        appears("Finish by a date")
        page.everyTargetIsBigEnough()
    }
}
