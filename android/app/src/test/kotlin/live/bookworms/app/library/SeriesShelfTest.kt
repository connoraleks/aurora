package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.put
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GenreFill
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.search.series
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.GroupBy
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SeriesShelfTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val opened = mutableListOf<String>()
    private val finds = mutableListOf<String>()
    private lateinit var library: LibraryModel
    private lateinit var shelf: ShelfModel

    private fun inSeries(title: String, status: String, position: Double, rating: Int? = null) = row(title, status, if (status == "finished") 100.0 else 0.0, "Brandon Sanderson", rating)
        .let { it.copy(book = it.book.copy(seriesName = "The Stormlight Archive", seriesPosition = position, seriesCount = 5, series = JsonPrimitive("997"))) }

    private fun stormlight() {
        service.books = listOf(inSeries("The Way of Kings", "finished", 1.0), inSeries("Words of Radiance", "finished", 2.0), inSeries("Edgedancer", "finished", 2.5, rating = 9), row("Emma", "want_to_read", author = "Jane Austen"))
        service.inSeries = mapOf("997" to (Series.key("The Stormlight Archive") to listOf(MissingBook("oath", "Oathbringer", null, 3.0), MissingBook("rhythm", "Rhythm of War", null, null))))
    }

    private fun show(by: GroupBy, layout: Layout = Layout.Covers) {
        val copies = copiesHere()
        shelf = ShelfModel(service, copies, ME)
        val notes = Notes()
        val adding = Adding(service, shelf, BookActions(service, shelf, notes))
        val mine = MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes)
        val looks = ShelfLooks(service, copies, ME, notes)
        library = LibraryModel(service, shelf, TagStore(service, copies, ME), mine.all, MutableStateFlow(null), copies, ME)
        library.group(by)
        library.show(layout)
        page.setContent {
            BookWormsTheme {
                CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) {
                    LibraryScreen(shelf, library, mine, looks, adding, false, {}, finds::add, {}, fill = { _, _, _ -> }, discover = { _, _ -> }, stack = { _, _ -> }, open = opened::add)
                }
            }
        }
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun appears(words: String) = there(hasText(words) or hasContentDescription(words))
    private fun to(what: SemanticsMatcher) = page.onNode(what).also { page.onNode(hasScrollToNodeAction()).performScrollToNode(what) }
    private fun says(words: String) = to(hasContentDescription(words))

    @Test fun `a series says how far you are, numbers its books, and keeps a place for the ones you don't have`() {
        stormlight()
        show(GroupBy.Series)
        appears("The Stormlight Archive")
        there(hasText("3 of 5 read · Next up: #3 Oathbringer"))
        says("The Way of Kings by Brandon Sanderson, book 1").assertIsDisplayed()
        says("Edgedancer by Brandon Sanderson, book 2.5, 4.5 stars").assertIsDisplayed()
        page.onNode(hasText("#2.5"), useUnmergedTree = true).assertIsDisplayed()
        there(hasContentDescription("Oathbringer, book 3, not in your library"))
        says("Rhythm of War, not in your library").assertIsDisplayed()
        page.onAllNodes(hasText("Not in your library"), useUnmergedTree = true).assertCountEquals(2)
        page.everyTargetIsBigEnough()
        says("Oathbringer, book 3, not in your library").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened == listOf("oath") }
        says("Emma by Jane Austen").assertIsDisplayed()
    }

    @Test fun `Add puts it on Want to read, where its place was`() {
        stormlight()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shelve")) answer.await() }
        show(GroupBy.Series)
        there(hasContentDescription("Add Oathbringer"))
        says("Add Oathbringer").performClick()
        page.waitForIdle()
        says("Add Oathbringer").assertIsNotEnabled().performClick()
        answer.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Add Oathbringer")).fetchSemanticsNodes().isEmpty() }
        assertEquals(1, service.asked.count { it == "shelve oath want_to_read null" })
        assertEquals("want_to_read", service.books.single { it.bookId == "oath" }.status)
    }

    @Test fun `what couldn't be added is said, and can be tried again`() {
        stormlight()
        service.before = { if (it.startsWith("shelve")) throw BackendError(null, "", "") }
        show(GroupBy.Series)
        there(hasContentDescription("Add Oathbringer"))
        says("Add Oathbringer").performClick()
        there(hasText("Couldn't add Oathbringer."))
        page.onNodeWithText("OK").performClick()
        says("Add Oathbringer").assertIsEnabled()
    }

    @Test fun `held, a book you don't have offers where to put it`() {
        stormlight()
        show(GroupBy.Series)
        val name = "Oathbringer, book 3, not in your library"
        there(hasContentDescription(name))
        assertEquals("More ways to add", says(name).fetchSemanticsNode().config[SemanticsActions.OnLongClick].label)
        says(name).performTouchInput { longClick(topCenter + Offset(0f, 30f)) }
        appears("See the book")
        page.onNodeWithText("Reading now").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.books.any { it.bookId == "oath" && it.status == "reading" } }
    }

    @Test fun `as a list the numbers come before the titles`() {
        stormlight()
        show(GroupBy.Series, Layout.List)
        appears("#2.5 Edgedancer")
        there(hasText("#3 Oathbringer"))
        to(hasText("Rhythm of War")).assertIsDisplayed()
        page.everyTargetIsBigEnough()
        says("Add Rhythm of War").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.any { it == "shelve rhythm want_to_read null" } }
        to(hasText("#3 Oathbringer")).performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened == listOf("oath") }
    }

    @Test fun `folded, a series keeps its places to itself`() {
        stormlight()
        show(GroupBy.Series)
        there(hasContentDescription("Add Oathbringer"))
        page.onNode(isHeading() and hasText("The Stormlight Archive")).performClick()
        page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasContentDescription("Add Oathbringer")).fetchSemanticsNodes().isEmpty() }
        page.onNodeWithText("3 of 5 read · Next up: #3 Oathbringer").assertIsDisplayed()
    }

    // Genres

    @Test fun `it says that it's finding genres, and then how to set one yourself`() {
        val answer = CompletableDeferred<Unit>()
        service.books = listOf(row("Dune", "finished", 100.0), row("Emma", "finished", 100.0))
        service.genreFills += GenreFill(2, 0)
        service.before = { if (it == "findGenres") answer.await() }
        show(GroupBy.Genre)
        there(hasText("Finding genres for 2 books… Shelves fill in as they’re found."))
        answer.complete(Unit)
        there(hasText("To shelve a book yourself, open it and choose Edit details in its ⋯ menu."))
        page.onNodeWithText("No genres found yet").assertIsDisplayed()
    }

    @Test fun `with a genre for each it says nothing`() {
        service.books = listOf(row("Dune", "finished", 100.0).let { it.copy(book = it.book.copy(subjects = listOf("science-fiction"), subjectsCheckedAt = "2026-12-01")) })
        show(GroupBy.Genre)
        appears("Science fiction")
        page.onNode(hasText("To shelve a book yourself", substring = true)).assertDoesNotExist()
        assertTrue(service.asked.none { it == "findGenres" })
    }
}
