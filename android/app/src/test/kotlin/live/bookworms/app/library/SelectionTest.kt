package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isOff
import androidx.compose.ui.test.isOn
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.test.espresso.Espresso
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.search.series
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.You
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** Picking several books in the Library, and what can be done with them. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SelectionTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Dune", "reading", 20.0, updated = "2026-12-05T10:00:00Z"), row("Emma", "want_to_read"), row("Circe", "want_to_read"), row("Maus", "finished", 100.0, rating = 8))
    }
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
    private val places = Places().apply { select(Tab.Library) }

    @Composable
    private fun App() = BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun named(name: String) = page.onNode(hasClickAction() and (hasContentDescription(name) or hasText(name)))
    private fun back() = page.runOnUiThread { Espresso.pressBackUnconditionally() }

    private fun select() {
        there(hasContentDescription("Filter and view"))
        named("Filter and view").performClick()
        page.onNode(hasText("Select books") and hasClickAction()).performScrollTo().performClick()
        there(hasText("None selected"))
    }

    private fun start() {
        page.setContent { App() }
        select()
    }

    /** A book to pick. */
    private fun book(title: String) = page.onNode(isToggleable() and (hasContentDescription(title, substring = true) or hasText(title)))
    private fun pick(vararg titles: String) = titles.forEach { title ->
        page.onNode(hasScrollToNodeAction()).performScrollToNode(isToggleable() and (hasContentDescription(title, substring = true) or hasText(title)))
        val on = page.onAllNodes(isToggleable() and isOn() and (hasContentDescription(title, substring = true) or hasText(title))).fetchSemanticsNodes().isNotEmpty()
        book(title).performSemanticsAction(SemanticsActions.OnClick) // It may be under the bar.
        there(isToggleable() and (if (on) isOff() else isOn()) and (hasContentDescription(title, substring = true) or hasText(title)))
    }
    private fun choose(what: String) = page.onNode(hasText(what) and hasClickAction() and hasAnyAncestor(isPopup())).performClick()

    @Test fun `a tap picks a book and drops it again, and nothing else can be done with one`() {
        start()
        page.onNode(isHeading() and hasText("Select books")).assertExists()
        page.onNode(hasContentDescription("Add a book")).assertDoesNotExist()
        for (what in listOf("Move to…", "More for these books", "Remove from library")) named(what).assertIsNotEnabled()
        book("Dune").performClick()
        there(hasText("1 selected"))
        book("Dune").performClick()
        there(hasText("None selected"))
        pick("Emma", "Circe")
        book("Emma").assertIsOn()
        there(hasText("2 selected"))
        named("Move to…").assertIsEnabled()
        page.everyTargetIsBigEnough()
        pick("Emma")
        book("Emma").assertIsOff()
        there(hasText("1 selected"))
        book("Dune").performTouchInput { longClick() }
        page.onNode(isPopup()).assertDoesNotExist()
        assertEquals("no page opened", 1, places.stack(Tab.Library).size)
        named("Stop selecting").performClick()
        gone(isToggleable())
        page.onNode(isHeading() and hasText("Library")).assertExists()
    }

    @Test fun `all that show, or none, also in a list`() {
        start()
        named("Select all").performClick()
        there(hasText("4 selected"))
        named("Select none").performClick()
        there(hasText("None selected"))
        named("Filter and view").performClick()
        page.onNode(hasText("Select books") and hasClickAction()).assertDoesNotExist()
        named("List").performClick()
        named("Want to read").performClick()
        back()
        gone(isDialog())
        named("Select all").performClick()
        there(hasText("2 selected"))
        page.onNode(hasContentDescription("More options for Emma")).assertDoesNotExist()
        pick("Emma")
        there(hasText("1 selected"))
        page.everyTargetIsBigEnough()
    }

    @Test fun `Back stops it, and so does turning to Discover elsewhere`() {
        start()
        pick("Emma")
        back()
        gone(isToggleable())
        assertEquals(Tab.Library, places.tab)
        select()
        page.runOnIdle { places.discover() }
        gone(hasText("None selected"))
        page.runOnIdle { places.turn(false) }
        there(hasContentDescription("Filter and view"))
        page.onNode(isToggleable()).assertDoesNotExist()
    }

    @Test fun `on another tab the bar waits`() {
        start()
        pick("Emma")
        page.runOnIdle { places.select(Tab.You) }
        gone(hasText("1 selected"))
        page.runOnIdle { places.select(Tab.Library) }
        there(hasText("1 selected"))
    }

    @Test fun `they move together, and one Undo brings them back`() {
        start()
        pick("Dune", "Emma")
        named("Move to…").performClick()
        choose("Read, date unknown")
        there(hasText("Moved 2 books to Read"))
        gone(hasText("2 selected"))
        assertEquals(listOf("finished", "finished"), service.books.take(2).map { it.status })
        page.onNodeWithText("Undo").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.books[0].status == "reading" && service.books[1].status == "want_to_read" }
    }

    @Test fun `a format for all of them`() {
        start()
        pick("Dune", "Emma")
        named("More for these books").performClick()
        choose("Ebook")
        there(hasText("Set 2 books to Ebook"))
        assertEquals(listOf("ebook", "ebook", null, null), service.books.map { it.format })
    }

    @Test fun `removing them asks first`() {
        start()
        pick("Emma", "Circe")
        named("Remove from library").performClick()
        there(hasText("Remove 2 books from your library?"))
        page.onNodeWithText("Their progress history, ratings and reviews go too.").assertExists()
        page.onNodeWithText("Cancel").performClick()
        there(hasText("2 selected"))
        named("Remove from library").performClick()
        page.onNode(hasText("Remove") and hasClickAction()).performClick()
        there(hasText("Removed 2 books"))
        assertEquals(listOf("Dune", "Maus"), service.books.map { it.book.title })
    }

    @Test fun `when it fails they stay picked, and it's said`() {
        service.before = { if (it.startsWith("moveBooks")) throw BackendError(500, "", "") }
        start()
        pick("Dune", "Emma")
        named("Move to…").performClick()
        choose("Didn't finish")
        there(hasText("The books didn't move.", substring = true))
        page.onNodeWithText("OK").performClick()
        there(hasText("2 selected"))
        named("Move to…").assertIsEnabled()
    }

    /** Two are on their way to Read when you stop selecting. [answer] is what holds them up. */
    private fun stoppedMeanwhile(answer: CompletableDeferred<Unit>) {
        service.before = { if (it.startsWith("moveBooks")) answer.await() }
        start()
        pick("Dune", "Emma")
        named("Move to…").performClick()
        choose("Read, date unknown")
        named("Stop selecting").performClick()
        gone(hasContentDescription("Stop selecting"))
    }

    @Test fun `what was still being saved when you stopped doesn't end the next picking`() {
        val answer = CompletableDeferred<Unit>()
        stoppedMeanwhile(answer)
        answer.complete(Unit)
        there(hasText("Moved 2 books to Read"))
        select()
        pick("Circe")
        there(hasText("1 selected"))
    }

    @Test fun `nor when you're picking again before it's saved`() {
        val answer = CompletableDeferred<Unit>()
        stoppedMeanwhile(answer)
        select()
        answer.complete(Unit)
        there(hasText("Moved 2 books to Read"))
        pick("Circe")
        there(hasText("1 selected"))
    }

    @Test fun `when it fails after you stopped it's said then, not at the next picking`() {
        val answer = CompletableDeferred<Unit>()
        stoppedMeanwhile(answer)
        answer.completeExceptionally(BackendError(500, "", ""))
        there(hasText("The books didn't move.", substring = true))
        page.onNode(isDialog()).assertDoesNotExist()
        select()
        page.onNode(isDialog()).assertDoesNotExist()
    }

    @Test fun `what's picked stays when Android closes the app`() {
        val again = StateRestorationTester(page)
        again.setContent { App() }
        select()
        pick("Emma")
        again.emulateSavedInstanceStateRestore()
        there(hasText("1 selected"))
        book("Emma").assertIsOn()
    }

    @Test fun `books your series still miss can't be added meanwhile`() {
        service.books = listOf(row("Dune", "finished", 100.0).let { it.copy(book = it.book.copy(seriesName = "Dune", seriesPosition = 1.0, seriesCount = 2, series = JsonPrimitive("9"))) })
        service.inSeries = mapOf("9" to (Series.key("Dune") to listOf(MissingBook("m", "Dune Messiah", null, 2.0))))
        page.setContent { App() }
        there(hasContentDescription("Filter and view"))
        named("Filter and view").performClick()
        named("Series").performScrollTo().performClick()
        back()
        there(hasContentDescription("Add Dune Messiah"))
        select()
        gone(hasContentDescription("Add Dune Messiah"))
        page.onNode(hasContentDescription("Dune Messiah", substring = true)).assertIsNotEnabled()
        named("Select all").performClick()
        there(hasText("1 selected"))
    }

    @Test @Config(qualifiers = "w640dp-h360dp-land-xhdpi")
    fun `on a low screen the bar is one line`() {
        start()
        val bar = listOf("Stop selecting", "Move to…").map { named(it).getUnclippedBoundsInRoot() }
        assertTrue(bar[0].top < bar[1].bottom && bar[1].top < bar[0].bottom)
        page.everyTargetIsBigEnough()
    }
}
