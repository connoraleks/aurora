package live.bookworms.app.library

import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.search.series
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SeriesStackKey
import live.bookworms.app.shell.StackKey
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.Tab.Library
import live.bookworms.rules.GroupBy
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class StackPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true))
    private val copies = copiesHere()

    private fun draw(name: String, shown: SemanticsMatcher, by: GroupBy = GroupBy.Status, layout: Layout = Layout.Covers, stackSeries: Boolean = false, at: OpenedPage? = null, then: ComposeUiTest.() -> Unit = {}) {
        fill()
        left(LibraryArrangement(by, stackSeries = stackSeries), layout)
        picture(name, until = shown, then = then) {
            MainScreen(service, copies, Account(ME, "sam@example.com"), remember { Places().apply { select(Tab.Library); at?.let(::open) } }) {}
        }
    }

    private fun fill() {
        fun king(title: String, number: Int, status: String, finished: String?, rating: Int? = null, percent: Double = 100.0) = row(title, status, percent, "Brandon Sanderson", rating, finished = finished)
            .let { it.copy(book = it.book.copy(seriesName = "The Stormlight Archive", seriesPosition = number.toDouble(), seriesCount = 5, series = JsonPrimitive("997"))) }
        service.books = listOf(
            row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison", updated = "2026-12-09"),
            row("Hollow Pines", "finished", 100.0, "R. J. Okafor", rating = 8, finished = "2026-12-01"),
            row("Salt and Starlight", "finished", 100.0, "June Hartley", rating = 10, finished = "2026-11-01").copy(stackId = "t1"),
            king("The Way of Kings", 1, "finished", "2024-03-01", 9), king("Words of Radiance", 2, "finished", "2025-08-01"), king("Edgedancer", 3, "finished", "2026-01-11", 7),
            row("Paper Boats", "finished", 100.0, "Lin Moreau", rating = 5, finished = "2025-10-01").copy(stackId = "t1"),
            row("Winter Bees", "finished", 100.0, "Ida Strand", finished = "2024-09-01").copy(stackId = "t1"),
            row("The Quiet Tide", "want_to_read", author = "Ines Moreau", updated = "2026-12-05").copy(stackId = "t2"),
            row("Violet Hour", "want_to_read", author = "A. K. Lindqvist", updated = "2026-12-04").copy(stackId = "t2"),
            row("A Map of Rain", "want_to_read", author = "Sol Vega", updated = "2026-12-03"),
        )
        service.stacks = mapOf("t1" to "Rainy days", "t2" to "Books with maps in the front and a list of kings")
        service.inSeries = mapOf("997" to (Series.key("The Stormlight Archive") to listOf(MissingBook("oath", "Oathbringer", null, 4.0), MissingBook("rhythm", "Rhythm of War", null, 5.0))))
    }

    /** What was picked the last time stands again. */
    private fun left(arrangement: LibraryArrangement, layout: Layout) = runBlocking {
        val shelf = ShelfModel(service, copies, ME) { 0 }
        LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), MutableStateFlow(null), copies, ME).apply {
            arrange(arrangement)
            show(layout)
        }
        // Whatever is asked of the copies next waits until that's written.
        copies.remove(ME, "nothing")
    }

    private fun ComposeUiTest.wait(what: SemanticsMatcher) = waitUntil(null, 5_000) { waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.reach(what: SemanticsMatcher) = onNode(hasScrollToNodeAction()).performScrollToNode(what)
    private val rainy = hasContentDescription("Stack Rainy days", substring = true)

    @Test fun stacks() = draw("stacks", rainy)
    @Test fun `stacks of series`() = draw("stacks-series", hasContentDescription("Stack The Stormlight Archive", substring = true), stackSeries = true) { wait(rainy) }
    @Test fun `stacks by year in a list`() = draw("stacks-list", hasText("Stack of 3 books", substring = true), GroupBy.Year, Layout.List) { reach(hasText("Read in 2024")) }

    @Test fun `picking stacks`() = draw("stacks-picking", rainy) {
        onNode(hasContentDescription("Filter and view")).performClick()
        wait(hasText("Select books"))
        onNode(hasText("Select books")).performScrollTo().performClick()
        wait(rainy and isToggleable())
        onNode(rainy).performSemanticsAction(SemanticsActions.OnClick)
        wait(hasText("3 selected"))
        onNode(hasContentDescription("More for these books")).performClick()
        wait(hasText("Stack"))
    }

    @Test fun `a stack's menu`() = draw("stack-menu", rainy) {
        onNode(rainy).performSemanticsAction(SemanticsActions.OnLongClick)
        wait(hasText("Unstack all"))
    }

    @Test fun `a stack`() = draw("stack", hasText("Read 2024–26"), at = StackKey("t1")) { wait(hasText("Rainy days")) }
    @Test fun `a series' stack`() = draw("stack-series", hasText("3 of 5 read", substring = true), at = SeriesStackKey(Series.key("The Stormlight Archive"))) { wait(hasContentDescription("Rhythm of War", substring = true)) }
}
