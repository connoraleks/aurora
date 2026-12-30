package live.bookworms.app.timer

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import java.time.Instant
import kotlinx.coroutines.delay
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.RunningTimer
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SettingsKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class TimerBarTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()
    private val turns = StateRestorationTester(page)

    /** 25 minutes in, by the phone's own clock. */
    private fun began(minutes: Long = 25) = Instant.now().minusSeconds(minutes * 60 + 5).toString()
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Piranesi", percent = 41.0, author = "Susanna Clarke", id = "c1").copy(format = "physical", totalPages = 272), row("Circe", id = "c2"))
        book = BookRow("book-c1", "Piranesi", authors = listOf("Susanna Clarke"))
        now = Instant.now().toString()
    }
    private val places = Places()

    private fun time(minutes: Long = 25, paused: String? = null) {
        service.timer = RunningTimer("c1", "book-c1", "Piranesi", "Susanna Clarke", began(minutes), paused, 0)
    }

    private fun show() {
        val copies = copiesHere()
        val account = Account(ME, "sam@example.com")
        turns.setContent { BookWormsTheme { MainScreen(service, copies, account, places) {} } }
        page.waitForIdle()
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun appears(words: String) = until { page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun isThere(name: String) = until { page.onAllNodes(hasContentDescription(name)).fetchSemanticsNodes().isNotEmpty() }
    private fun isGone(name: String) = until { page.onAllNodes(hasContentDescription(name)).fetchSemanticsNodes().isEmpty() }

    private fun minutes(read: String) = until { page.onAllNodes(hasSetTextAction() and hasText(read)).fetchSemanticsNodes().isNotEmpty() }

    // The sheet is known by its ✕: "Log progress" is a button on Home as well.
    @Test fun `without a timer there's no bar`() {
        show()
        page.onNode(hasContentDescription("Pause")).assertDoesNotExist()
    }

    @Test fun `pause, and on again`() {
        time()
        show()
        isThere("Reading timer running, Piranesi")
        named("Pause").performClick()
        isThere("Reading timer paused, Piranesi")
        named("Resume").performClick()
        isThere("Reading timer running, Piranesi")
        assertEquals(listOf("pauseTimer", "resumeTimer"), service.asked.filter { it.endsWith("eTimer") })
    }

    /** TalkBack hears what it's for, once: no seconds, and nothing that announces itself. */
    @Test fun `the seconds aren't told`() {
        time()
        show()
        isThere("Reading timer running, Piranesi")
        val told = page.onNodeWithContentDescription("Reading timer running, Piranesi").fetchSemanticsNode()
        assertNull(told.config.getOrNull(SemanticsProperties.LiveRegion))
        assertNull(told.config.getOrNull(SemanticsProperties.Text))
        assertTrue(page.onAllNodes(hasText("25:", substring = true)).fetchSemanticsNodes().isEmpty())
    }

    @Test fun `stop and log pauses it, and saving ends it`() {
        // The timer may be known before your books are.
        service.before = { if (it == "library") delay(500) }
        time()
        show()
        isThere("Stop and log")
        named("Stop and log").performClick()
        until { service.timer?.pausedAt != null }
        minutes("25")
        page.onNode(hasSetTextAction() and hasText("25")).performScrollTo().assertIsDisplayed()
        page.onNodeWithText("Saving ends the timer. Change the time if you stepped away.").assertExists()
        page.onNode(hasSetTextAction() and hasText("Page you're on")).performScrollTo().performTextInput("136")
        button("Save").performClick()
        until { service.timer == null }
        assertEquals(25, service.logged.single().minutes)
        isGone("Reading timer paused, Piranesi")
    }

    @Test fun `closing the sheet leaves it paused`() {
        time()
        show()
        isThere("Stop and log")
        named("Stop and log").performClick()
        isThere("Cancel")
        named("Cancel").performClick()
        isGone("Cancel")
        isThere("Reading timer paused, Piranesi")
        assertEquals(0, service.logged.size)
    }

    @Test fun `the sheet and its minutes are there after the phone turns`() {
        time()
        show()
        isThere("Stop and log")
        named("Stop and log").performClick()
        isThere("Cancel")
        turns.emulateSavedInstanceStateRestore()
        minutes("25")
    }

    @Test fun `a book this phone doesn't know yet`() {
        time()
        val both = service.books
        service.books = both.drop(1)
        show()
        isThere("Stop and log")
        service.books = both
        named("Stop and log").performClick()
        appears("I finished the book")
    }

    @Test fun `and one it can't find`() {
        time()
        service.books = service.books.drop(1)
        show()
        isThere("Stop and log")
        service.before = { if (it == "library") throw BackendError(null, "offline", "") }
        named("Stop and log").performClick()
        appears("You're offline. Check your connection and try again.")
        named("Cancel").performClick()
        isGone("Cancel")
    }

    @Test fun `throwing it away asks first`() {
        time()
        show()
        isThere("Discard timer")
        named("Discard timer").performClick()
        page.onNodeWithText("Discard this timer?").assertIsDisplayed()
        page.onNodeWithText("The time you read isn't saved.").assertIsDisplayed()
        button("Cancel").performClick()
        page.waitForIdle()
        assertTrue(service.timer != null)
        named("Discard timer").performClick()
        button("Discard").performClick()
        until { service.timer == null }
        isGone("Discard timer")
    }

    // From a book's page

    @Test fun `started from a book's page`() {
        places.open(BookKey("book-c1"))
        show()
        appears("Start timer")
        button("Start timer").performScrollTo().performClick()
        isThere("Reading timer running, Piranesi")
        page.onNodeWithText("Start timer").assertDoesNotExist()
        assertEquals("c1", service.timer?.shelfId)
    }

    @Test fun `logging from the page of the book that's timed takes its time and ends it`() {
        time()
        places.open(BookKey("book-c1"))
        show()
        appears("Page you're on") { button("Log progress").performClick() }
        minutes("25")
        page.onNode(hasSetTextAction() and hasText("Page you're on")).performScrollTo().performTextInput("136")
        button("Save").performClick()
        until { service.timer == null }
        assertEquals(25, service.logged.single().minutes)
    }

    @Test fun `another book's timer has nothing to do with it`() {
        time()
        service.timer = service.timer!!.copy(shelfId = "c2", bookId = "book-c2", title = "Circe")
        places.open(BookKey("book-c1"))
        show()
        appears("Start timer")
        appears("Page you're on") { button("Log progress").performClick() }
        page.onNodeWithText("Counts toward a minutes goal and your hours.").assertExists()
    }

    private fun appears(words: String, first: () -> Unit) {
        isThere("Status: Reading")
        first()
        appears(words)
    }

    // Room

    @Test @Config(fontScale = 2f)
    fun `the page's last line ends over the bar, also with large text`() {
        time()
        places.open(SettingsKey)
        show()
        isThere("Pause")
        appears("Book Worms 0.1")
        page.onNode(hasScrollAction() and !hasSetTextAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, 100_000f) }
        page.waitForIdle()
        val end = page.onNodeWithText("Book Worms 0.1").getUnclippedBoundsInRoot().bottom
        val top = minOf(page.onNodeWithContentDescription("Reading timer running, Piranesi").getUnclippedBoundsInRoot().top, named("Pause").getUnclippedBoundsInRoot().top)
        assertTrue("$end under $top", end <= top)
        page.everyTargetIsBigEnough()
    }

    @Test fun `every button is big enough`() {
        time()
        show()
        isThere("Pause")
        page.everyTargetIsBigEnough()
    }
}
