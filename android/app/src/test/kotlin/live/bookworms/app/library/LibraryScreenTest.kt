package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.LongPage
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
class LibraryScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))
    private val opened = mutableListOf<String>()
    private val toTop = mutableIntStateOf(0)

    private var discovering by mutableStateOf(false)
    private var finds = 0
    private var imports = 0
    private var checks by mutableIntStateOf(0)

    private fun show() {
        val model = ShelfModel(service, copies, ME)
        page.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { LibraryScreen(model, discovering, { discovering = it }, { finds++ }, { imports++ }, checks, toTop.intValue, { list, head -> LongPage(null, list = list) { item("head") { head() }; item("rows") { Text("Books for you") } } }, opened::add) } }
        }
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun cover(says: String) = page.onNodeWithContentDescription(says)
    private fun place(says: String): DpRect = cover(says).getUnclippedBoundsInRoot()
    private fun scrollTo(what: String) = page.onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription(what) or hasText(what))

    private fun fails(status: Int?) {
        service.before = { throw BackendError(status, "", "") }
    }

    @Test fun `a shelf for each status, with how many stand on it`() {
        service.books = listOf(
            row("Piranesi", percent = 41.8, author = "Susanna Clarke"), row("Circe", "finished", 100.0, rating = 9), row("Emma", "finished", 100.0),
            row("Dune", "want_to_read"), row("Ulysses", "did_not_finish", 12.0),
        )
        show()
        appears("5 books, 2 read")
        heading("Library").assertIsDisplayed()
        for ((shelf, count) in listOf("Reading now" to "1 book", "Read" to "2 books", "Want to read" to "1 book", "Didn't finish" to "1 book")) {
            scrollTo(shelf)
            page.onNode(isHeading() and hasText(shelf) and hasText(count)).assertIsDisplayed()
        }
    }

    @Test fun `with nothing read it only says how many`() {
        service.books = listOf(row("Dune", "want_to_read"))
        show()
        appears("1 book")
    }

    @Test fun `TalkBack hears the book, and how far you are or your stars, and a tap opens it`() {
        service.books = listOf(
            row("Piranesi", percent = 41.8, author = "Susanna Clarke"), row("Circe", "finished", 100.0, "Madeline Miller", rating = 9),
            row("Emma", "finished", 100.0, "Jane Austen"), row("Beowulf", "want_to_read", author = null),
        )
        show()
        appears("4 books, 2 read")
        for (says in listOf("Piranesi by Susanna Clarke, 41%", "Circe by Madeline Miller, 4.5 stars", "Emma by Jane Austen", "Beowulf")) {
            scrollTo(says)
            cover(says).assertIsDisplayed().assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Button)).performClick()
        }
        assertEquals(listOf("Piranesi", "Circe", "Emma", "Beowulf").map { "book-$it" }, opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `odd books keep the grid in line`() {
        val endless = "A very long title that never seems to end ".repeat(8).take(300)
        service.books = listOf(row(endless, updated = "2026-12-03"), row("No author", author = null, updated = "2026-12-02"), row("Plain", percent = 50.0, updated = "2026-12-01"), row("Next row", updated = "2026-11-01"))
        show()
        appears("4 books")
        val (long, bare, plain, next) = listOf("$endless by Ana Writer, 0%", "No author, 0%", "Plain by Ana Writer, 50%", "Next row by Ana Writer, 0%").map(::place)
        assertEquals(listOf(long.top, long.top), listOf(bare.top, plain.top))
        assertEquals(long.width.value, plain.width.value, 1f)
        assertEquals(long.height.value, plain.height.value, 1f)
        assertTrue(next.top >= long.bottom && next.left == long.left)
        assertTrue(plain.right <= 391.5.dp)
    }

    @Test fun `three to a row on a phone`() = columns(3)

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `four from 600 wide`() = columns(4)

    @Test @Config(qualifiers = "w1280dp-h800dp-land-xhdpi")
    fun `more on a tablet, so a cover stays a cover's size`() = columns(8)

    private fun columns(expected: Int) {
        service.books = List(12) { row("Book $it", "want_to_read", author = null, updated = "2026-12-${28 - it}") }
        show()
        appears("12 books")
        val top = place("Book 0").top
        assertEquals(expected, (0 until 12).count { place("Book $it").top == top })
    }

    @Test fun `without a connection your books stay, with a line that says so`() {
        runBlocking { ShelfModelTest.keep(copies, listOf(row("Piranesi", percent = 41.0, author = null))) }
        fails(null)
        show()
        appears("These may be out of date. You're not connected.")
        cover("Piranesi, 41%").assertIsDisplayed()
    }

    @Test fun `when the service fails they stay too`() {
        runBlocking { ShelfModelTest.keep(copies, listOf(row("Piranesi", percent = 41.0, author = null))) }
        fails(500)
        show()
        appears("These may be out of date. Couldn't load your library.")
        cover("Piranesi, 41%").assertIsDisplayed()
    }

    @Test fun `a first start without a connection says so, and tries again`() {
        fails(null)
        show()
        appears("You're not connected. Connect to see your books.")
        page.everyTargetIsBigEnough()
        service.before = {}
        service.books = listOf(row("Emma", author = null))
        page.onNode(hasClickAction() and hasText("Try again")).performClick()
        appears("1 book")
        cover("Emma, 0%").assertIsDisplayed()
    }

    @Test fun `a library that can't be loaded never looks empty`() {
        fails(500)
        show()
        appears("Couldn't load your library.")
        page.onNodeWithText("Try again").assertIsDisplayed()
        page.onNodeWithText("Your library is empty.").assertDoesNotExist()
    }

    @Test fun `trying again shows that it's trying`() {
        fails(500)
        show()
        appears("Couldn't load your library.")
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        page.onNodeWithText("Try again").performClick()
        page.onNodeWithText("Couldn't load your library.").assertIsDisplayed()
        page.onNodeWithContentDescription("Try again").assertIsDisplayed()
        answer.complete(Unit)
        appears("Your library is empty.")
    }

    @Test fun `while a first load takes long, places for books show`() {
        service.before = { CompletableDeferred<Unit>().await() }
        show()
        page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.onAllNodes(hasContentDescription("Loading your library")).fetchSemanticsNodes().isNotEmpty() }
        page.onNodeWithText("Your library is empty.").assertDoesNotExist()
    }

    @Test fun `an empty library says so, and leads to Search`() {
        show()
        appears("Your library is empty.")
        page.onNodeWithText("Add a book").performClick()
        page.onNodeWithContentDescription("Add a book").performClick()
        assertEquals(2, finds)
        page.onNodeWithText("Import your books").performClick()
        assertEquals(1, imports)
    }

    @Test fun `imported books that wait to be checked are told of over the others`() {
        service.books = listOf(row("Emma", author = null))
        checks = 1
        show()
        appears("1 imported book to check")
        checks = 3
        appears("3 imported books to check")
        page.onNodeWithText("3 imported books to check").performClick()
        assertEquals(1, imports)
        checks = 0
        page.waitForIdle()
        page.onNodeWithText("imported", substring = true).assertDoesNotExist()
    }

    @Test fun `Discover is its other half, under the same head`() {
        service.books = listOf(row("Emma", author = null))
        show()
        appears("1 book")
        page.onNodeWithText("Discover").performClick()
        appears("Books for you")
        heading("Library").assertIsDisplayed()
        page.onNodeWithText("Discover").assertIsSelected()
        page.onNodeWithText("My books").performClick()
        appears("1 book")
    }

    @Test fun `pulling down asks again`() {
        service.books = listOf(row("Emma", author = null))
        show()
        appears("1 book")
        service.books = listOf(row("Emma", author = null), row("Circe", author = null))
        page.onNode(hasScrollToNodeAction()).performTouchInput { swipeDown(startY = top + 50, endY = bottom - 50, durationMillis = 600) }
        appears("2 books")
        assertEquals(2, service.asked.count { it == "library" })
    }

    @Test fun `a thousand books scroll to the last shelf and back`() {
        service.books = List(1000) { row("Book $it", listOf("reading", "finished", "want_to_read", "did_not_finish")[it % 4], author = null) }
        show()
        appears("1,000 books, 250 read")
        for (shelf in listOf("Read", "Want to read", "Didn't finish")) {
            scrollTo(shelf)
            page.onNode(isHeading() and hasText(shelf) and hasText("250 books")).assertIsDisplayed()
        }
        page.runOnIdle { toTop.intValue++ }
        page.waitForIdle()
        heading("Library").assertIsDisplayed()
    }
}
