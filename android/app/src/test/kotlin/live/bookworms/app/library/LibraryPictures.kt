package live.bookworms.app.library

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.waitUntilExactlyOneExists
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.Session
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.FoundBook
import live.bookworms.rules.GroupBy
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class LibraryPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true))
    private val copies = SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies"))

    /** [then] can change the library, so each size [fill]s it anew. */
    private fun draw(name: String, shown: String, fill: () -> Unit = {}, then: ComposeUiTest.() -> Unit = {}) = picture(name, until = hasText(shown), then = then) {
        remember { fill() }
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { select(Tab.Library) }) {}
    }

    private fun fill() {
        service.books = listOf(
            row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison", updated = "2026-12-09"),
            row("The Glass Orchard", percent = 63.0, author = "Theo Vance", updated = "2026-12-08"),
            row("Small Hours", percent = 0.0, author = null, updated = "2026-12-07"),
            row("Night Trains of the Upper Valley and Other Unreliable Timetables", percent = 99.6, author = "P. Q. Abernathy-Featherstone", updated = "2026-12-06"),
            row("Hollow Pines", "finished", 100.0, "R. J. Okafor", rating = 8, finished = "2026-12-01"),
            row("Salt and Starlight", "finished", 100.0, "June Hartley", rating = 10, finished = "2026-11-01"),
            row("Paper Boats", "finished", 100.0, "Lin Moreau", rating = 5, finished = "2026-10-01"),
            row("Winter Bees", "finished", 100.0, "Ida Strand", finished = "2026-09-01"),
            row("The Quiet Tide", "want_to_read", author = "Ines Moreau", updated = "2026-12-05"),
            row("Violet Hour", "want_to_read", author = "A. K. Lindqvist", updated = "2026-12-04"),
            row("A Map of Rain", "want_to_read", author = "Sol Vega", updated = "2026-12-03"),
            row("Clockmaker's Son", "did_not_finish", 12.0, "E. Marsh", rating = 3),
        )
    }

    @Test fun library() {
        fill()
        draw("library", "12 books")
    }

    /** With the catalog's books of its series, and a number for each. */
    private fun fillSeries() {
        fun one(title: String, status: String, position: Double, rating: Int? = null, percent: Double = if (status == "finished") 100.0 else 0.0) = row(title, status, percent, "Brandon Sanderson", rating)
            .let { it.copy(book = it.book.copy(seriesName = "The Stormlight Archive", seriesPosition = position, seriesCount = 5, series = JsonPrimitive("997"))) }
        fill()
        service.books += listOf(one("The Way of Kings", "finished", 1.0, 9), one("Words of Radiance", "finished", 2.0), one("Edgedancer", "did_not_finish", 2.5, percent = 41.0))
        service.inSeries = mapOf("997" to (Series.key("The Stormlight Archive") to listOf(MissingBook("oath", "Oathbringer", null, 3.0), MissingBook("rhythm", "Rhythm of War", null, 4.0), MissingBook("wind", "Wind and Truth: Book Five of the Stormlight Archive", null, null))))
    }

    private fun fillShelves() {
        fill()
        service.mine = listOf(
            MyShelf("s1", "Rainy days", "Slow books with a storm outside, to read with tea.", listOf("The Lantern Keeper", "Winter Bees", "A Map of Rain", "Salt and Starlight")),
            MyShelf("s2", "Loaned out", null, listOf("Hollow Pines")), MyShelf("s3", "For the club"), MyShelf("s4", "Books with maps in the front and a list of kings in the back"),
        )
    }

    private fun ComposeUiTest.wait(what: SemanticsMatcher) = waitUntil(null, 5_000) { waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.shelves(choice: String) {
        onNode(hasContentDescription("Shelf")).performClick()
        wait(hasText(choice))
        onNode(hasText(choice)).performClick()
        waitForIdle()
    }

    @Test fun `library shelf menu`() {
        fillShelves()
        draw("library-shelf-menu", "12 books") {
            shelves("Rainy days (4)")
            wait(hasText("4 books"))
            onNode(hasContentDescription("Shelf")).performClick()
            wait(hasText("New shelf"))
        }
    }

    @Test fun `library shelf`() {
        fillShelves()
        draw("library-shelf", "12 books") {
            shelves("Rainy days (4)")
            wait(hasText("4 books"))
        }
    }

    @Test fun `library shelf rename`() {
        fillShelves()
        draw("library-shelf-rename", "12 books") {
            shelves("Rainy days (4)")
            shelves("Rename this shelf")
            wait(hasText("Rename shelf"))
        }
    }

    @Test fun `library shelves in order`() {
        fillShelves()
        draw("library-shelves-order", "12 books") {
            shelves("Reorder shelves")
            wait(hasText("Drag the handles", substring = true))
        }
    }

    /** What was picked the last time stands again. */
    private fun left(arrangement: LibraryArrangement, layout: Layout) = runBlocking {
        val shelf = ShelfModel(service, copies, ME) { 0 }
        LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), copies, ME).apply {
            arrange(arrangement)
            show(layout)
        }
        // Whatever is asked of the copies next waits until that's written.
        copies.remove(ME, "nothing")
    }

    /** The catalog's books may come after the page. Then from the top, or it would stand elsewhere. */
    private fun ComposeUiTest.reach(book: String) {
        val page = onNode(hasScrollToNodeAction())
        waitUntil("the catalog's books are there", 5_000) { waitForIdle(); runCatching { page.performScrollToNode(hasContentDescription(book, substring = true)) }.isSuccess }
        page.performScrollToIndex(0)
        page.performScrollToNode(hasContentDescription(book, substring = true))
    }

    @Test fun `library by series`() {
        fillSeries()
        left(LibraryArrangement(GroupBy.Series), Layout.Covers)
        draw("library-series", "15 books", then = { reach("Wind and Truth") })
    }

    @Test fun `library as a list`() {
        fillSeries()
        left(LibraryArrangement(GroupBy.Series), Layout.List)
        draw("library-list", "15 books", then = { reach("Add Wind and Truth") })
    }

    @Test fun `library as a list, filtered`() {
        fill()
        left(LibraryArrangement(GroupBy.Author), Layout.List)
        draw("library-filter", "12 books", then = {
            onNode(hasContentDescription("Filter and view")).performClick()
            waitForIdle()
            onNode(hasText("Read") and hasAnyAncestor(hasContentDescription("Status"))).performClick()
            onNode(hasContentDescription("Close")).performClick()
            waitUntilExactlyOneExists(hasText("Clear"), 5_000)
        })
    }

    @Test fun `a book's menu`() {
        fill()
        draw("library-menu", "12 books", then = { onNode(hasContentDescription("The Lantern Keeper", substring = true)).performSemanticsAction(SemanticsActions.OnLongClick) })
    }

    @Test fun `a book's menu, on its shelves`() {
        fillShelves()
        draw("library-menu-shelves", "12 books") {
            onNode(hasContentDescription("The Lantern Keeper", substring = true)).performSemanticsAction(SemanticsActions.OnLongClick)
            wait(hasText("Add to shelf…"))
            onNode(hasText("Add to shelf…")).performClick()
            wait(hasText("New shelf…"))
        }
    }

    @Test fun `its shelves on a book's page`() {
        fillShelves()
        draw("library-book-shelves", "12 books") {
            onNode(hasContentDescription("The Lantern Keeper", substring = true)).performSemanticsAction(SemanticsActions.OnClick)
            wait(hasText("Shelves"))
            onNode(hasText("Shelves")).performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
            wait(hasText("New shelf"))
            onNode(hasText("New shelf")).performScrollTo()
        }
    }

    @Test fun `library by your shelves`() {
        fillShelves()
        draw("library-by-shelf", "12 books") {
            onNode(hasContentDescription("Filter and view")).performClick()
            wait(hasText("My shelves"))
            onNode(hasText("My shelves")).performScrollTo().performClick()
            onNode(hasContentDescription("Close")).performClick()
            wait(hasText("Rainy days"))
        }
    }

    @Test fun `adding books to a shelf`() {
        service.found = { listOf(FoundBook("The Rain in the Orchard", authors = listOf("Theo Vance"), publishedYear = 2019, openLibraryId = "OL1W"), FoundBook("Rain Over Every Roof in the Long City of Small Wet Birds", authors = listOf("P. Q. Abernathy-Featherstone"), publishedYear = 2021, googleBooksId = "g1")) }
        draw("library-shelf-fill", "12 books", ::fillShelves) {
            shelves("Rainy days (4)")
            wait(hasText("4 books"))
            onNode(hasContentDescription("Add books")).performClick()
            wait(hasText("Add to Rainy days"))
            onNode(hasSetTextAction()).performTextInput("rain")
            wait(hasText("More books"))
            wait(hasText("Some results powered by Google."))
            onNode(hasContentDescription("Add The Rain in the Orchard")).performSemanticsAction(SemanticsActions.OnClick)
            wait(hasText("On Want to read too"))
            wait(hasText("5 books")) // On the page under it.
        }
    }

    @Test fun `library's options`() {
        fillSeries()
        draw("library-options", "15 books", then = { onNode(hasContentDescription("Filter and view")).performClick() })
    }

    @Test fun `picking several books`() {
        fill()
        draw("library-select", "12 books", then = {
            onNode(hasContentDescription("Filter and view")).performClick()
            waitForIdle()
            onNode(hasText("Select books")).performScrollTo().performClick()
            for (title in listOf("The Lantern Keeper", "Small Hours")) {
                val book = hasContentDescription(title, substring = true) and isToggleable()
                waitUntilExactlyOneExists(book, 5_000)
                onNode(book).performSemanticsAction(SemanticsActions.OnClick)
            }
            waitUntilExactlyOneExists(hasText("2 selected"), 5_000)
        })
    }

    @Test fun `library, first start without a connection`() {
        service.before = { throw BackendError(null, "", "") }
        draw("library-offline", "You're not connected. Connect to see your books.")
    }
}
