package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextReplacement
import io.github.jan.supabase.postgrest.from
import java.io.File
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.CopyChange
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.rules.Format
import live.bookworms.rules.Series
import live.bookworms.rules.TitleSeries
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
class EditDetailsTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend().apply {
        books = listOf(row("Red Rising", id = "c1").let { it.copy(book = it.book.copy(seriesName = "Red Rising", seriesPosition = 1.0, subjects = listOf("fantasy"))) })
    }
    private val notes = Notes()
    private val shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
    private val actions = BookActions(service, shelf, notes) { "2026-12-29" }
    private var open by mutableStateOf(true)
    private val turns by lazy { StateRestorationTester(page) }

    private fun have(change: (ShelfRow) -> ShelfRow) {
        service.books = service.books.map(change)
    }

    private fun show(named: TitleSeries? = null, kind: Boolean = false) {
        val row = service.books[0]
        turns.setContent { BookWormsTheme { if (open) EditDetailsSheet(row, named, kind, actions) { open = false } } }
        appears("Edit details")
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun closes() = page.waitUntil(5_000) { page.waitForIdle(); !open }
    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun field(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun choose(name: String, choice: String) {
        page.onNode(hasClickAction() and hasContentDescription(name, substring = true)).performScrollTo().performClick()
        page.waitForIdle()
        page.onNode(hasScrollToNodeAction() and hasAnyAncestor(isDialog())).performScrollToNode(hasText(choice))
        page.onNode(isSelectable() and hasText(choice)).performClick()
        page.waitForIdle()
    }

    private fun changes() = service.asked.filter { it.startsWith("saveCopy") || it.startsWith("setComicKind") }

    @Test fun `it opens on what the book has`() {
        show()
        page.onNode(hasSetTextAction() and hasText("Red Rising")).assertExists()
        page.onNode(hasSetTextAction() and hasText("1")).assertExists()
        page.onNodeWithContentDescription("Genre: The book's own genre").assertExists()
        page.onNodeWithContentDescription("Format: Not set").assertExists()
        page.onNodeWithText("Kind of comic").assertDoesNotExist()
        page.onNodeWithText("Guessed from the title.").assertDoesNotExist()
    }

    @Test fun `nothing changed, nothing saved`() {
        show()
        button("Save").performClick()
        closes()
        assertEquals(emptyList<String>(), changes())
    }

    @Test fun `only what changed is saved`() {
        show()
        choose("Format", "Audiobook")
        button("Save").performClick()
        closes()
        assertEquals(listOf("saveCopy c1 ${CopyChange.Format("audiobook")}"), changes())
    }

    @Test fun `all of it at once`() {
        have { it.copy(format = "ebook", ownGenre = "fantasy") }
        show(kind = true)
        field("Number in the series").performTextReplacement("2,5")
        choose("Genre", "Horror")
        choose("Format", "Not set")
        choose("Kind of comic", "Manga volume")
        page.onNodeWithText("Changes the book for everyone who has it.").assertExists()
        button("Save").performClick()
        closes()
        assertEquals(
            listOf("setComicKind book-c1 manga", "saveCopy c1 ${listOf(CopyChange.Series("Red Rising", 2.5), CopyChange.Genre("horror"), CopyChange.Format(null)).joinToString()}"),
            changes(),
        )
    }

    @Test fun `out of the series, and back in the book's`() {
        show()
        button("Not in a series").performClick()
        page.waitForIdle()
        button("Not in a series").assertDoesNotExist()
        button("Use the book's series").performClick()
        page.onNode(hasSetTextAction() and hasText("Red Rising")).assertExists()
        button("Not in a series").performClick()
        button("Save").performClick()
        closes()
        assertEquals(listOf("saveCopy c1 ${CopyChange.Series("", null)}"), changes())
    }

    @Test fun `a series guessed from the title says so`() {
        have { it.copy(book = it.book.copy(seriesName = null, seriesPosition = null)) }
        show(named = TitleSeries("Red Rising Saga", 1.0))
        page.onNode(hasSetTextAction() and hasText("Red Rising Saga")).assertExists()
        page.onNodeWithText("Guessed from the title.").assertExists()
        field("Number in the series").performTextReplacement("2")
        page.onNodeWithText("Guessed from the title.").assertDoesNotExist()
    }

    @Test fun `a number that isn't one is told where it is`() {
        show()
        field("Number in the series").performTextReplacement("ten")
        button("Save").performClick()
        appears("The number should be like 1, 2 or 2.5.")
        assertEquals(emptyList<String>(), changes())
    }

    @Test fun `when it doesn't save everything stays`() {
        service.before = { if (it.startsWith("saveCopy")) throw BackendError(500, "", "") }
        show()
        choose("Format", "Ebook")
        button("Save").performClick()
        appears("Couldn't save that. Something went wrong on our end. Try again in a moment.")
        page.onNodeWithContentDescription("Format: Ebook").assertExists()
        assertTrue(open)
    }

    @Test fun `a typed series asks before it's lost, also after the phone turned`() {
        show()
        field("Series").performTextReplacement("Mine")
        turns.emulateSavedInstanceStateRestore()
        page.onNode(hasSetTextAction() and hasText("Mine")).assertExists()
        page.onNodeWithContentDescription("Cancel").performClick()
        appears("Discard what you wrote?")
    }

    @Test fun `every target takes a finger`() {
        show(kind = true)
        page.everyTargetIsBigEnough()
    }
}
