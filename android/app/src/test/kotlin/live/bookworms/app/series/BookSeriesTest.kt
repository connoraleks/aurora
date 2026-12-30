package live.bookworms.app.series

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.SeriesAnswer
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.BookSeriesKey
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.Author
import live.bookworms.rules.FoundBook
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
class BookSeriesTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun dune(n: Int, title: String, id: String? = null) = FoundBook(title, authors = listOf("Frank Herbert"), publishedYear = 1960 + n, bookId = id, openLibraryId = "OL${n}W", seriesPosition = n.toDouble())
    private val service = FakeBackend().apply {
        books = listOf(row("Dune", "finished", author = "Frank Herbert", id = "c1").let { it.copy(book = it.book.copy(seriesName = "Dune", seriesPosition = 1.0)) })
        seriesOf = { SeriesAnswer("Frank Herbert", listOf(dune(1, "Dune", "book-c1"), dune(2, "Dune Messiah"), dune(3, "Children of Dune"))) }
    }
    /** Two of them are yours, so even without the catalog it's a series. */
    private fun twoOfThem() {
        service.books += row("Children of Dune", "reading", author = "Frank Herbert", id = "c3").let { it.copy(book = it.book.copy(seriesName = "Dune", seriesPosition = 3.0)) }
    }
    private val notes = Notes()
    private val opened = mutableListOf<Any>()

    private fun show(key: BookSeriesKey = BookSeriesKey("Dune", "Frank Herbert"), until: String = "2. Dune Messiah") {
        val shelf = ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME)
        val adding = Adding(service, shelf, BookActions(service, shelf, notes))
        val model = BookSeriesModel(service, shelf, key)
        page.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { BookSeriesPage(model, adding, opened::add, { opened += it }) {} } }
        }
        appears(until)
    }

    private fun button(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun named(name: String) = page.onNode(hasClickAction() and hasContentDescription(name))
    /** Your library and the catalogs answer in either order, so what needs both can come a moment after the books. */
    private fun says(words: String) {
        appears(words)
        page.onNode(hasText(words)).performScrollTo().assertIsDisplayed()
    }
    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words)).fetchSemanticsNodes().isNotEmpty() }

    @Test fun `every book in order, yours marked`() {
        show()
        page.onNode(isHeading() and hasText("Dune")).assertIsDisplayed()
        says("3 books · 1 in your library")
        says("1. Dune")
        says("1961 · Read")
        says("3. Children of Dune")
        says("1963")
        button("Series · Frank Herbert").performClick()
        button("1. Dune").performScrollTo().performClick()
        button("2. Dune Messiah").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); opened.size == 3 }
        assertEquals(listOf("Frank Herbert", "book-c1", "cat-Dune Messiah"), opened.map { (it as? Author)?.name ?: it })
        page.everyTargetIsBigEnough()
    }

    @Test fun `the rest is added at once, and what went in is said`() {
        show(until = "Add the other 2 books")
        button("Add the other 2 books").performClick()
        appears("3 books · 3 in your library")
        button("Add the other 2 books").assertDoesNotExist()
        assertEquals("Added 2 books to Want to read", notes.now.value?.text)
        says("1962 · Want to read")
    }

    @Test fun `one is added from its row, and then may be what you're reading`() {
        show()
        named("Want to read Dune Messiah").performScrollTo().performClick()
        appears("Added to Want to read")
        says("3 books · 2 in your library")
        button("Add the other book").assertIsDisplayed()
        button("Reading it now?").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.books.any { it.status == "reading" } }
    }

    @Test fun `more than ten are asked about first, and one press adds sixty at most`() {
        service.seriesOf = { SeriesAnswer("Frank Herbert", (1..70).map { dune(it, "Dune $it") }) }
        service.books = emptyList()
        show(until = "Add all 70 books")
        button("Add all 70 books").performClick()
        says2("Add 60 books to Want to read?")
        says2("You can take any of them off again.")
        assertTrue(service.asked.none { it.startsWith("addToCatalog") })
        button("Add them").performClick()
        appears("70 books · 60 in your library")
        button("Add the other 10 books").assertExists()
    }

    private fun says2(words: String) = page.onNode(hasText(words)).assertIsDisplayed()

    @Test fun `without the catalog yours are there, and it can be asked again`() {
        twoOfThem()
        service.before = { if (it.startsWith("seriesBooks")) throw BackendError(503, "website", "") }
        show(until = "Couldn't load the whole series. Try again in a moment.")
        appears("1. Dune")
        says("2 books · 2 in your library")
        button("Try again").assertExists()
        page.onAllNodes(hasText("Add", substring = true) and hasClickAction()).assertCountEquals(0)
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("2. Dune Messiah")
        page.onNode(hasText("Couldn't load the whole series.", substring = true)).assertDoesNotExist()
    }

    @Test fun `nothing is offered while one half is on its way`() {
        twoOfThem()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("seriesBooks")) answer.await() }
        show(until = "Loading the rest of the series…")
        says("1. Dune")
        page.onNode(hasText("in your library", substring = true)).assertDoesNotExist()
        page.onAllNodes(hasText("Add", substring = true) and hasClickAction()).assertCountEquals(0)
        answer.complete(Unit)
        appears("Add the other book")
    }

    @Test fun `nothing is counted or offered before your library is there`() {
        val library = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("library")) library.await() }
        show()
        page.onNode(hasText("in your library", substring = true)).assertDoesNotExist()
        page.onNode(hasText("Add", substring = true) and hasClickAction()).assertDoesNotExist()
        library.complete(Unit)
        appears("Add the other 2 books")
        says("3 books · 1 in your library")
    }

    @Test fun `without your library it says so, and trying again asks for that too`() {
        service.before = { if (it.startsWith("library")) throw BackendError(null, "offline", "") }
        show()
        says("Couldn't load your library. Try again in a moment.")
        page.onNode(hasText("in your library", substring = true)).assertDoesNotExist()
        service.before = {}
        button("Try again").performScrollTo().performClick()
        appears("Add the other 2 books")
        page.onNode(hasText("Couldn't load your library.", substring = true)).assertDoesNotExist()
        button("Try again").assertDoesNotExist()
    }

    @Test fun `a series nobody knows`() {
        service.seriesOf = { SeriesAnswer() }
        service.books = emptyList()
        show(BookSeriesKey("Nothing"), until = "No books found.")
        says("Series")
    }
}
