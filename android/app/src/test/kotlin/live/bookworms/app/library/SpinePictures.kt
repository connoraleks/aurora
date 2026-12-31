package live.bookworms.app.library

import androidx.compose.runtime.remember
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.SpineAnswer
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.OpenedPage
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.StackKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.GroupBy
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.SpinePalette
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Books standing spine-out: every binding and every lettering. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class SpinePictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true))
    private val copies = copiesHere()

    private class Bound(val title: String, val author: String, val genre: String?, val pages: Int, val colors: SpinePalette? = null, val series: Pair<String, Double>? = null)

    private fun colors(base: String, accent: String, ink: String) = SpinePalette(base, accent, ink)
    private val shelf = listOf(
        Bound("The Lantern Keeper", "Mara Ellison", "fantasy", 480, colors("#2a1c22", "#c9405a", "#e8d9b8")), Bound("Hollow Pines", "R. J. Okafor", "horror", 330, colors("#1d2733", "#b3262e", "#f1ead8")),
        Bound("A Short Walk Under Water", "June Hartley", "fantasy", 220, colors("#cdb99a", "#6b4a2b", "#3b2a1a")), Bound("The Orbit of Small Things", "Sol Vega", "science-fiction", 290, colors("#2f9db0", "#0d2a30", "#ffffff")),
        Bound("Violet Hour", "A. K. Lindqvist", "thriller", 610, colors("#3a2a5c", "#e0a030", "#f4e6c0")), Bound("Animals of the Farm", "Lin Moreau", "classics", 140), Bound("Paper Boats", "Lin Moreau", "literary-fiction", 300),
        Bound("The Quiet Tide", "Ines Moreau", null, 410, colors("#f4f1e8", "#1f3f8f", "#1f3f8f")), Bound("Iron Winter", "Tomas Berg", "dystopian", 520, colors("#5a1414", "#e8c9c9", "#ffffff")), Bound("Salt", "June Hartley", "history", 900, colors("#d9c9a2", "#a02020", "#201812")),
        Bound("How to Cook for One", "Ida Strand", "cooking", 260, colors("#f2b632", "#20407a", "#20407a")), Bound("The Tower: Volume One of the Long Road", "Ada King", "fantasy", 700, colors("#101010", "#d0c040", "#d0c040"), "The Long Road" to 1.0),
        Bound("The Drawing of the Four", "Ada King", "fantasy", 420, colors("#22182c", "#9a8fc0", "#cfc6ea"), "The Long Road" to 2.0), Bound("Wasteland", "Ada King", "horror", 560, colors("#241a10", "#c08030", "#f0d8a0"), "The Long Road" to 3.0),
        Bound("Laughing Matters", "Bo Lind", "humor", 240, colors("#8fc7a8", "#d0402e", "#12331f")), Bound("Business as Usual", "Kim Doe", "business", 310, colors("#0f4c3a", "#e7e2cf", "#ffffff")), Bound("Fog", "", "mystery", 350, colors("#8a8f98", "#23262b", "#15171a")),
        Bound("Letters from the Lighthouse at the End of the World", "Mara Ellison", "young-adult", 380, colors("#12355b", "#f2c14e", "#f2f2f2")), Bound("Verses", "Ida Strand", "poetry", 90),
    )

    private fun draw(name: String, shown: SemanticsMatcher, by: GroupBy = GroupBy.Status, at: OpenedPage? = null, stacked: Boolean = false, then: ComposeUiTest.() -> Unit = {}) {
        fun row(book: Bound, i: Int) = row(book.title, if (i < 13) "finished" else "want_to_read", 100.0, book.author.ifEmpty { null }, finished = if (i < 13) "2026-11-${30 - i}" else null, updated = "2026-10-${30 - i}T10:00:00Z").run {
            copy(
                ownGenre = book.genre, stackId = if (stacked && i in 2..5) "t1" else null,
                book = this.book.copy(pageCount = book.pages, coverUrl = "https://covers.example/$i".takeIf { book.colors != null }, seriesName = book.series?.first, seriesPosition = book.series?.second, seriesCount = 5.takeIf { book.series != null }, series = JsonPrimitive("997").takeIf { book.series != null }),
            )
        }
        service.books = listOf(row("Reading Rain", percent = 42.0, author = "Mara Ellison", updated = "2026-12-09")) + shelf.mapIndexed { i, book -> row(book, i) }
        service.stacks = if (stacked) mapOf("t1" to "Rainy days") else emptyMap()
        service.inSeries = mapOf("997" to (Series.key("The Long Road") to listOf(MissingBook("glass", "Wizard and Glass Mountains", null, 4.0), MissingBook("wolves", "Wolves", null, 5.0))))
        runBlocking {
            val shelf = ShelfModel(service, copies, ME) { 0 }
            LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), MutableStateFlow(null), copies, ME).apply {
                arrange(LibraryArrangement(by))
                show(Layout.Spines)
            }
            copies.remove(ME, "nothing")
        }
        val palettes = shelf.withIndex().mapNotNull { (i, book) -> book.colors?.let { "https://covers.example/$i" to it } }.toMap()
        repeat(9) { service.spines += SpineAnswer(palettes, 0) }
        picture(name, until = shown, then = then) {
            MainScreen(service, copies, Account(ME, "sam@example.com"), remember { Places().apply { select(Tab.Library); at?.let(::open) } }) {}
        }
    }

    private fun ComposeUiTest.wait(what: SemanticsMatcher) = waitUntil(null, 5_000) { waitForIdle(); onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun ComposeUiTest.reach(what: SemanticsMatcher) {
        val page = onNode(hasScrollToNodeAction())
        waitUntil(null, 5_000) { waitForIdle(); runCatching { page.performScrollToNode(what) }.isSuccess }
        // Looking for what wasn't there yet left the page further down.
        page.performScrollToIndex(0)
        page.performScrollToNode(what)
    }
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()

    @Test fun spines() = draw("spines", book("The Lantern Keeper")) { reach(book("Verses")) }
    @Test fun `a series and what it misses`() = draw("spines-series", hasText("The Long Road"), GroupBy.Series) { wait(hasText("Next up", substring = true)); reach(book("Wolves")) }
    @Test fun `a stack among them, while picking`() = draw("spines-picking", book("Stack Rainy days"), stacked = true) {
        onNode(hasContentDescription("Filter and view")).performClick()
        wait(hasText("Select books"))
        onNode(hasText("Select books")).performScrollTo().performClick()
        wait(hasText("None selected"))
        for (what in listOf("Stack Rainy days", "Salt by")) {
            reach(book(what))
            onNode(book(what)).performSemanticsAction(SemanticsActions.OnClick)
        }
        wait(hasText("5 selected"))
    }
    @Test fun `a stack opened`() = draw("spines-stack", book("Violet Hour"), at = StackKey("t1"), stacked = true) { wait(hasText("Rainy days")) }
    @Test fun `how to show them`() = draw("spines-options", book("The Lantern Keeper")) {
        onNode(hasContentDescription("Filter and view")).performClick()
        wait(hasText("Show as"))
        onNodeWithText("Show as").performScrollTo()
    }
}
