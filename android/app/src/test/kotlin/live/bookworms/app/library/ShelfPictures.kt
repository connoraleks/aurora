package live.bookworms.app.library

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.AccessibilityAction
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsPropertyKey
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.LayoutDirection
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.GroupBy
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.MissingBook
import live.bookworms.rules.PageTheme
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Your bookcase on every kind of board. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class ShelfPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true))
    private val copies = copiesHere()

    private fun draw(name: String, look: ShelfLook, by: GroupBy = GroupBy.Status, layout: Layout = Layout.Covers, theme: PageTheme? = null, mirrored: Boolean = false, then: ComposeUiTest.() -> Unit = {}) {
        fun of(series: Double, row: live.bookworms.app.data.ShelfRow) = row.copy(book = row.book.copy(seriesName = "The Long Road", seriesPosition = series, seriesCount = 5, series = JsonPrimitive("997")))
        service.built = look
        service.books = listOf(
            row("Reading Rain", percent = 42.0, author = "Mara Ellison", updated = "2026-12-09"), row("Hollow Pines", percent = 7.0, author = "R. J. Okafor", updated = "2026-12-08"),
            row("The Lantern Keeper", "finished", author = "Mara Ellison", rating = 9, finished = "2026-11-20"), row("A Short Walk Under Water", "finished", author = "June Hartley", finished = "2026-11-10"),
            row("Violet Hour", "finished", rating = 7, finished = "2026-10-02").copy(stackId = "t1"), row("Salt", "finished", rating = 10, finished = "2025-10-01").copy(stackId = "t1"), row("Fog", "finished", finished = "2025-09-01").copy(stackId = "t1"),
            of(1.0, row("The Tower: Volume One of the Long Road", "finished", author = "Ada King", rating = 8, finished = "2026-08-01")), of(2.0, row("The Drawing of the Four", "want_to_read", author = "Ada King")), row("Verses", "want_to_read", author = "Ida Strand"),
        )
        service.stacks = mapOf("t1" to "Rainy days")
        service.inSeries = mapOf("997" to (Series.key("The Long Road") to listOf(MissingBook("glass", "Wizard and Glass Mountains", null, 4.0), MissingBook("wolves", "Wolves", null, 5.0))))
        runBlocking {
            val shelf = ShelfModel(service, copies, ME) { 0 }
            LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), MutableStateFlow(null), copies, ME).apply {
                arrange(LibraryArrangement(by))
                show(layout)
            }
            copies.remove(ME, "nothing")
        }
        picture(name, theme = theme, until = book("Reading Rain"), then = {
            // The stacks' names come after the books, which stand alone until then. By series there are none.
            if (by != GroupBy.Series) {
                reach(book("Rainy days"))
                onNode(hasScrollToNodeAction()).performScrollToIndex(0)
            }
            then()
        }) {
            CompositionLocalProvider(LocalLayoutDirection provides if (mirrored) LayoutDirection.Rtl else LayoutDirection.Ltr) {
                MainScreen(service, copies, Account(ME, "sam@example.com"), remember { Places().apply { select(Tab.Library) } }) {}
            }
        }
    }

    private fun ComposeUiTest.reach(what: SemanticsMatcher) {
        val page = onNode(hasScrollToNodeAction())
        waitUntil(null, 5_000) { waitForIdle(); runCatching { page.performScrollToNode(what) }.isSuccess }
        // Looking for what wasn't there yet left the page further down.
        page.performScrollToIndex(0)
        page.performScrollToNode(what)
    }
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()

    @Test fun oak() = draw("shelf-oak", ShelfLook(ShelfStyle.Oak)) { reach(book("Verses")) }
    @Test fun walnut() = draw("shelf-walnut", ShelfLook(ShelfStyle.Walnut, ShelfBack.Wood)) { reach(book("Verses")) }
    @Test fun white() = draw("shelf-white", ShelfLook(ShelfStyle.White, ShelfBack.Color, ShelfEdge.Thin)) { reach(book("Verses")) }
    @Test fun glass() = draw("shelf-glass", ShelfLook(ShelfStyle.Glass, ShelfBack.None)) { reach(book("Verses")) }
    @Test fun names() = draw("shelf-names", ShelfLook(ShelfStyle.Oak, ShelfBack.Blur, ShelfEdge.Names), theme = PageTheme(backdrop = "custom", backdropColor = "#7fb5a0")) { reach(book("Verses")) }
    @Test fun `a series and what it misses`() = draw("shelf-series", ShelfLook(ShelfStyle.Walnut, ShelfBack.Color), GroupBy.Series) { reach(book("Wolves")) }
    @Test fun `from right to left`() = draw("shelf-mirrored", ShelfLook(ShelfStyle.Glass, ShelfBack.Wood, ShelfEdge.Thin), mirrored = true) { reach(book("Verses")) }
    @Test fun spines() = draw("shelf-spines", ShelfLook(ShelfStyle.Oak), GroupBy.Series, Layout.Spines) { reach(book("Wolves")) }
    @Test fun `spines before planks`() = draw("shelf-spines-wood", ShelfLook(ShelfStyle.Walnut, ShelfBack.Wood), layout = Layout.Spines) { reach(book("Verses")) }

    private fun ComposeUiTest.tap(what: SemanticsMatcher) {
        waitUntil(null, 5_000) { waitForIdle(); onAllNodes(what).fetchSemanticsNodes().size == 1 }
        onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun named(name: String) = hasClickAction() and (hasText(name, substring = true) or hasContentDescription(name))
    private fun ComposeUiTest.options() {
        tap(named("Filter and view"))
        waitUntil(null, 5_000) { waitForIdle(); onAllNodes(hasText("Shelf style")).fetchSemanticsNodes().isNotEmpty() }
    }
    private fun ComposeUiTest.build() {
        options()
        tap(named("Bookcase look"))
        waitUntil(null, 5_000) { waitForIdle(); onAllNodes(hasText("Show as")).fetchSemanticsNodes().isEmpty() && onAllNodes(hasText("Shelf style")).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun `a style from the options`() = draw("shelf-options", ShelfLook(ShelfStyle.Walnut)) { options(); onNode(named("Bookcase look")).performScrollTo() }
    @Test fun `building it`() = draw("shelf-build", ShelfLook(ShelfStyle.Oak, ShelfBack.Wood)) { build() }
    @Test fun `building it further down`() = draw("shelf-build-back", ShelfLook(ShelfStyle.Glass, ShelfBack.Color, ShelfEdge.Thin)) { build(); onNode(named("Color") and hasClickAction()).performScrollTo() }
    @Test fun `building it without a style`() = draw("shelf-build-none", ShelfLook()) { build() }

    // Keepsakes among the books

    private val out = listOf(Keepsake.BookendLeft, Keepsake.Cat, Keepsake.Plant, Keepsake.Candle, Keepsake.Bookends, Keepsake.Globe, Keepsake.Mug)
    private val spots = mapOf(Keepsake.Plant to KeepsakeSpot("finished", "the lantern keeper"), Keepsake.Mug to KeepsakeSpot("want_to_read"), Keepsake.Globe to KeepsakeSpot("want_to_read"), Keepsake.Candle to KeepsakeSpot("want_to_read"))
    private fun keeps(name: String, style: ShelfStyle, back: ShelfBack = ShelfBack.Blur, edge: ShelfEdge = ShelfEdge.Labels, layout: Layout = Layout.Covers, mirrored: Boolean = false, theme: PageTheme? = null) =
        draw("keepsakes-$name", ShelfLook(style, back, edge, out, spots), layout = layout, theme = theme, mirrored = mirrored) { reach(hasContentDescription(Keepsake.Mug.says)) }

    @Test fun `keepsakes on oak`() = keeps("oak", ShelfStyle.Oak)
    @Test fun `keepsakes on thin glass before planks`() = keeps("glass", ShelfStyle.Glass, ShelfBack.Wood, ShelfEdge.Thin)
    @Test fun `keepsakes without a style`() = keeps("plain", ShelfStyle.None)
    @Test fun `keepsakes among spines`() = keeps("spines", ShelfStyle.Oak, layout = Layout.Spines, theme = PageTheme(backdrop = "custom", backdropColor = "#7fb5a0"))

    /** One of them, with what's done with it. */
    private fun close(name: String, style: ShelfStyle = ShelfStyle.Oak, theme: PageTheme? = null, act: SemanticsPropertyKey<AccessibilityAction<() -> Boolean>> = SemanticsActions.OnClick, then: ComposeUiTest.() -> Unit = {}) =
        draw("keepsake-$name", ShelfLook(style, keepsakes = out, spots = spots), theme = theme) {
            reach(hasContentDescription(Keepsake.Plant.says))
            onNode(hasContentDescription(Keepsake.Plant.says)).performSemanticsAction(act)
            waitUntil(null, 5_000) { waitForIdle(); onAllNodes(hasText("Put away")).fetchSemanticsNodes().isNotEmpty() }
            then()
        }

    @Test fun `a keepsake up close`() = close("card")
    @Test fun `a keepsake without a style`() = close("card-plain", ShelfStyle.None, PageTheme(backdrop = "custom", backdropColor = "#7fb5a0"))
    @Test fun `where a keepsake can go`() = close("card-move", ShelfStyle.White) { tap(named("Move to")); onNode(named("Bookcase look")).performScrollTo() }
    @Test fun `a keepsake's menu`() = close("menu", act = SemanticsActions.OnLongClick)
    @Test fun `keepsakes from right to left`() = keeps("mirrored", ShelfStyle.White, layout = Layout.Spines, mirrored = true)

    // Setting them out in Bookcase look

    private fun set(name: String, look: ShelfLook, theme: PageTheme? = null, then: ComposeUiTest.() -> Unit) {
        service.earned = look.keepsakes + Keepsake.Inkwell
        draw("keepsakes-$name", look, theme = theme) {
            build()
            waitUntil(null, 5_000) { waitForIdle(); onAllNodes(named("Inkwell, Critic stamp")).fetchSemanticsNodes().isNotEmpty() }
            then()
        }
    }

    @Test fun `the bookcase's look with keepsakes`() = set("build", ShelfLook(ShelfStyle.Oak, keepsakes = out)) {}
    @Test fun `setting keepsakes out`() = set("choose", ShelfLook(ShelfStyle.Oak, keepsakes = listOf(Keepsake.Plant, Keepsake.Cat, Keepsake.BookendLeft))) {
        tap(named("Globe, Not yet: finish books in 5 different genres"))
        onNode(hasContentDescription("Hourglass", substring = true)).performScrollTo()
    }
    @Test fun `keepsakes in a look without a style`() = set("build-plain", ShelfLook(keepsakes = listOf(Keepsake.Plant, Keepsake.Trophy)), PageTheme(backdrop = "custom", backdropColor = "#7fb5a0")) {}
}
