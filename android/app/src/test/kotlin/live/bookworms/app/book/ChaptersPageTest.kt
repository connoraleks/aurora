package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.AudibleEdition
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.AudioChapter
import live.bookworms.rules.TextChapter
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
class ChaptersPageTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        books = listOf(row("Piranesi", percent = 41.0, author = "Susanna Clarke", id = "c1").copy(totalPages = 272))
        chapters = ChapterLists(
            text = listOf(TextChapter("One", 0.0), TextChapter("Two", 12.5)), audio = listOf(AudioChapter("One", 0.0), AudioChapter("Two", 3_723.0)),
            audioSeconds = 25_080, textSource = "manual", audioSource = "audnexus", audibleAsin = "B08G9PRS1K",
        )
        editions = List(6) { AudibleEdition("A$it", "Piranesi $it", listOf("Susanna Clarke"), listOf("Chiwetel Ejiofor"), 25_080) }
    }
    private val notes = Notes()
    private val shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
    private val actions = BookActions(service, shelf, notes) { "2026-12-29" }
    private val turns by lazy { StateRestorationTester(page) }
    private var left = 0

    private fun show() {
        turns.setContent { BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(20.dp)) { ChaptersPage(viewModel { ChaptersModel(service, shelf, "book-c1") }, actions) { left++ } } } }
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText("Piranesi")).fetchSemanticsNodes().isNotEmpty() }
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun goes(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isEmpty() }
    private fun saves() = service.asked.filter { it.startsWith("saveChapters") }

    @Test fun `what's known about the book's chapters`() {
        show()
        appears("Book: 2 chapters, typed in by a reader")
        appears("Audiobook: 2 chapters, 6h 58m, from Audible (B08G9PRS1K)")
        button("Use a different audiobook edition").assertExists()
        named("Back").performClick()
        assertEquals(1, left)
    }

    @Test fun `without any it says so`() {
        service.chapters = ChapterLists()
        show()
        appears("Book: no chapter list yet.")
        appears("Audiobook: no chapter times yet.")
        button("Find audiobook chapter times").assertExists()
    }

    @Test fun `when they don't come it says so, and not that there are none`() {
        service.before = { if (it.startsWith("chapters")) throw BackendError(null, "", "") }
        show()
        appears("Couldn't load the chapters.")
        page.onNodeWithText("Book: no chapter list yet.").assertDoesNotExist()
        service.before = {}
        button("Try again").performClick()
        appears("Book: 2 chapters, typed in by a reader")
    }

    // Audible

    private fun search() {
        show()
        appears("Use a different audiobook edition")
        button("Use a different audiobook edition").performClick()
        appears("Audiobook chapters")
    }

    @Test fun `another edition's times take their place`() {
        search()
        page.onNode(hasSetTextAction()).assert(hasText("Piranesi Susanna Clarke"))
        assertTrue("Nothing is asked before you do", service.asked.none { it.startsWith("findAudible") })
        button("Search").performClick()
        appears("Piranesi 5")
        page.onAllNodes(hasText("Susanna Clarke · read by Chiwetel Ejiofor · 6h 58m")).assertCountEquals(6)
        service.after = { if (it == "useAudible book-c1 A1") service.chapters = service.chapters.copy(audibleAsin = "A1") }
        named("Use this: Piranesi 1").performScrollTo().performClick()
        goes("Audiobook chapters")
        appears("Audiobook: 2 chapters, 6h 58m, from Audible (A1)")
    }

    @Test fun `a second pick while one is being saved does nothing`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("useAudible")) answer.await() }
        search()
        button("Search").performClick()
        appears("Piranesi 5")
        named("Use this: Piranesi 1").performScrollTo().performClick()
        page.waitForIdle()
        named("Use this: Piranesi 2").assertIsNotEnabled()
        named("Use this: Piranesi 2").performClick()
        answer.complete(Unit)
        goes("Audiobook chapters")
        assertEquals(listOf("useAudible book-c1 A1"), service.asked.filter { it.startsWith("useAudible") })
    }

    @Test fun `an edition without times says so, and the others stay`() {
        service.before = { if (it.startsWith("useAudible")) throw BackendError(404, "website", "") }
        search()
        button("Search").performClick()
        appears("Piranesi 5")
        named("Use this: Piranesi 1").performScrollTo().performClick()
        appears("Audible has no chapter times for that edition. Try another, or type them in.")
        named("Use this: Piranesi 2").assertIsEnabled()
    }

    @Test fun `no match, and no answer`() {
        service.editions = emptyList()
        search()
        button("Search").performClick()
        appears("No matches. Try the title alone, or paste the Audible link.")
        service.before = { if (it.startsWith("findAudible")) throw BackendError(502, "website", "") }
        button("Search").performClick()
        appears("Audible search isn't responding. Try again.")
        service.before = { if (it.startsWith("findAudible")) throw BackendError(null, "", "") }
        button("Search").performClick()
        appears("You're offline. Check your connection and try again.")
    }

    // Typed

    private fun type() {
        show()
        appears("See or edit the lists")
        button("See or edit the lists").performClick()
        appears("Chapter titles may contain spoilers.")
    }

    @Test fun `the book's list, as you'd type it`() {
        type()
        field("The book's chapters").assert(hasText("One | 0%\nTwo | 12.5%"))
        field("Pages in your copy").assert(hasText("272"))
        field("The book's chapters").performTextReplacement("One | p. 1\nTwo | p. 40\nThree")
        service.after = { if (it.startsWith("saveChapters")) service.chapters = service.chapters.copy(text = List(3) { i -> TextChapter("$i", i * 10.0) }) }
        button("Save").performClick()
        appears("Saved 3 chapters.")
        assertEquals(listOf("saveChapters book-c1 text 272 null"), saves())
        named("Cancel").performClick() // Nothing is lost, so it doesn't ask.
        goes("Chapter titles may contain spoilers.")
        appears("Book: 3 chapters, typed in by a reader")
    }

    @Test fun `the audiobook's, with its length`() {
        type()
        page.onNode(isSelectable() and hasText("Audiobook")).performClick()
        field("The audiobook's chapters").assert(hasText("One | 0:00:00\nTwo | 1:02:03"))
        field("Audiobook length").assert(hasText("6:58"))
        field("The audiobook's chapters").performTextReplacement("")
        button("Save").performClick()
        appears("Cleared.")
        assertEquals(listOf("saveChapters book-c1 audio null 6:58"), saves())
    }

    @Test fun `what the website found wrong is said, and what you typed stays`() {
        service.before = { if (it.startsWith("saveChapters")) throw BackendError(400, "website", "", forReader = "Line 2 starts before the chapter above it.") }
        type()
        field("The book's chapters").performTextReplacement("One | 40%\nTwo | 10%")
        button("Save").performClick()
        appears("Line 2 starts before the chapter above it.")
        field("The book's chapters").assert(hasText("One | 40%\nTwo | 10%"))
        service.before = { if (it.startsWith("saveChapters")) throw BackendError(500, "website", "") }
        button("Save").performClick()
        appears("Couldn't save the chapters. Try again.")
        named("Cancel").performClick()
        appears("Discard what you wrote?")
    }

    @Test fun `what you typed is there after the phone turned`() {
        type()
        field("The book's chapters").performTextReplacement("Only one")
        turns.emulateSavedInstanceStateRestore()
        appears("Chapter titles may contain spoilers.")
        field("The book's chapters").assert(hasText("Only one"))
        named("Cancel").performClick()
        appears("Discard what you wrote?")
    }
}
