package live.bookworms.app.search

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.unit.dp
import java.io.File
import java.time.LocalDate
import kotlinx.coroutines.CompletableDeferred
import kotlinx.serialization.json.add
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ComicPage
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class ComicTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val saga = ComicSeries("33", "Saga (2012)", "Image Comics", 2012, null, 72, "issue")
    private fun issue(n: Int) = ComicIssue("m$n", "33", "Saga (2012)", "$n", n.toDouble(), "Saga (2012) #$n", storeDate = "2012-0$n-14", kind = "issue")
    private val service = FakeBackend().apply {
        issues = listOf(ComicPage(listOf(issue(1), issue(2)), true, mapOf("m1" to "Saga, Vol. 1")), ComicPage(listOf(issue(2), issue(3)), false, mapOf("m3" to "Saga, Vol. 1")))
    }
    private val notes = Notes()

    private fun show(what: @Composable (Adding) -> Unit) {
        val shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
        val adding = Adding(service, shelf, BookActions(service, shelf, notes) { "2026-12-29" }) { "2026-12-29" }
        page.setContent { BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { what(adding) } } }
        page.waitForIdle()
    }
    private fun series(of: ComicSeries = saga) = SeriesModel(service, of).let { model -> show { SeriesPage(model, it, notes) {} } }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun there(words: String) = page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); there(words) }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun row(name: String) = page.onNode(hasScrollToNodeAction()).performScrollToNode(hasText(name)).let { button(name) }

    @Test fun `a series, its issues, and the ones your trades have`() {
        series()
        appears("Saga (2012) #1")
        page.onNode(isHeading() and hasText("Saga (2012)")).assertIsDisplayed()
        page.onNodeWithText("Image Comics · 2012– · 72 issues").assertExists()
        page.onNodeWithText("In your Saga, Vol. 1").assertExists()
        page.onNodeWithText("Your Saga, Vol. 1 already has 1 of these.").assertExists()
        page.onNodeWithText("All 72 issues in one step. Ones already in your library stay as they are.").assertExists()
        page.everyTargetIsBigEnough()
    }

    @Test fun `the rest of its issues, each once`() {
        series()
        appears("Saga (2012) #1")
        row("More issues").performClick()
        until { "comicIssues 33 2" in service.asked && !there("More issues") }
        row("Saga (2012) #3").assertExists()
        assertEquals(1, page.onAllNodes(hasText("Saga (2012) #2")).fetchSemanticsNodes().size)
        page.onNode(hasScrollToNodeAction()).performScrollToNode(hasText("All 3 issues in one step. Ones already in your library stay as they are."))
        page.onNodeWithText("Your Saga, Vol. 1 already has 2 of these.").assertExists()
    }

    @Test fun `all of it read, on a day`() {
        service.marked = 71
        series()
        appears("Saga (2012) #1")
        page.onNode(isToggleable() and hasText("Finished on a date")).performClick()
        page.onNode(hasContentDescription("Finished on:", substring = true)).assertExists()
        button("I've read them all").performClick()
        until { notes.now.value != null }
        assertEquals("Marked 71 issues read.", notes.now.value?.text)
        assertEquals(1, service.asked.count { it == "addSeries 33 finished null ${LocalDate.now()}" })
    }

    @Test fun `all of it wanted, which has no day`() {
        service.marked = 1
        series()
        appears("Saga (2012) #1")
        page.onNode(isToggleable() and hasText("Finished on a date")).performClick()
        button("Want to read them all").performClick()
        until { notes.now.value != null }
        assertEquals("Added 1 issue to Want to read.", notes.now.value?.text)
        assertTrue("addSeries 33 want_to_read null null" in service.asked)
    }

    @Test fun `while it's added nothing can be tapped twice`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addSeries")) answer.await() }
        series()
        appears("Saga (2012) #1")
        button("I've read them all").performClick()
        until { service.asked.any { it.startsWith("addSeries") } }
        page.onNode(hasText("Want to read them all")).assertIsNotEnabled()
        answer.complete(Unit)
        until { notes.now.value != null }
        button("Want to read them all").assertIsEnabled()
    }

    @Test fun `a series that couldn't be added says why`() {
        service.before = { if (it.startsWith("addSeries")) throw BackendError(503, "website", "", forReader = "The comic database is busy.") }
        series()
        appears("Saga (2012) #1")
        button("I've read them all").performClick()
        appears("The comic database is busy.")
        assertNull(notes.now.value)
    }

    @Test fun `a one-shot has nothing to add at once`() {
        service.issues = listOf(ComicPage(listOf(issue(1))))
        series(saga.copy(issueCount = 1))
        appears("Saga (2012) #1")
        page.onNodeWithText("Add the whole series").assertDoesNotExist()
    }

    @Test fun `issues that didn't come are asked for again`() {
        service.before = { if (it.startsWith("comicIssues")) throw BackendError(500, "", "") }
        series()
        appears("Couldn't load this series. Try again in a minute.")
        service.before = {}
        button("Try again").performClick()
        appears("Saga (2012) #1")
    }

    @Test fun `later issues that didn't come leave the others there`() {
        service.before = { if (it == "comicIssues 33 2") throw BackendError(500, "", "") }
        series()
        appears("Saga (2012) #1")
        row("More issues").performClick()
        appears("Couldn't load this series. Try again in a minute.")
        assertTrue(there("Saga (2012) #2"))
        service.before = {}
        button("More issues").performClick()
        until { !there("More issues") }
        assertTrue(!there("Couldn't load this series. Try again in a minute."))
    }

    @Test fun `an issue goes where you say, and that's said`() {
        series()
        appears("Saga (2012) #1")
        row("Saga (2012) #1").performClick()
        appears("Single issue")
        button("Reading").assertIsSelected()
        button("Want to read").performClick()
        button("Add").performClick()
        until { !there("Single issue") }
        assertTrue("shelve comic-m1 want_to_read null" in service.asked)
        assertEquals("Added to Want to read", notes.now.value?.text)
    }

    @Test fun `an issue that wasn't added stays open and says why`() {
        service.before = { if (it.startsWith("addComic")) throw BackendError(503, "website", "", forReader = "The comic database is busy.") }
        show { ComicSheet(issue(1), it, notes) {} }
        appears("Single issue")
        button("Add").performClick()
        appears("The comic database is busy.")
        assertTrue(there("Single issue"))
        page.everyTargetIsBigEnough()
    }
}
