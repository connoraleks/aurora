package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.SpineAnswer
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.search.CatalogMoves
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.StackKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.SpinePalette
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The Library with its books standing spine-out. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SpinesScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Piranesi", percent = 40.0)) + listOf("Circe", "Dune", "Emma").mapIndexed { i, title -> row(title, "want_to_read").copy(libraryPlace = i + 1) }
    }
    private val places = Places().apply { select(Tab.Library) }
    private val account = Account(ME, "sam@example.com")
    private var wide by mutableStateOf(411.dp)

    private fun start(spines: Boolean = true) {
        page.setContent { BookWormsTheme { Box(Modifier.width(wide)) { MainScreen(service, copiesHere, account, places) {} } } }
        there(hasContentDescription("Filter and view"))
        if (!spines) return
        val tiles = hasClickAction() and (hasContentDescription(" by ", substring = true) or hasContentDescription("Stack ", substring = true)) and !hasContentDescription("Piranesi", substring = true)
        there(tiles)
        options { tap(named("Spines")) }
        until { page.onAllNodes(tiles).fetchSemanticsNodes().let { all -> all.isNotEmpty() && all.all { it.boundsInRoot.height <= 150 * density } } }
    }
    private val copiesHere = copiesHere()

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun named(name: String) = hasClickAction() and (hasContentDescription(name) or hasText(name))
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()
    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun hold(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnLongClick)
    }
    private fun options(pick: () -> Unit) {
        tap(hasContentDescription("Filter and view"))
        there(hasText("Show as"))
        pick()
        tap(named("Close"))
        gone(hasText("Show as"))
    }
    private val grid = hasScrollToNodeAction()
    private fun to(what: SemanticsMatcher): Rect {
        there(grid)
        page.onNode(grid).performScrollToNode(what)
        return page.onNode(what).fetchSemanticsNode().boundsInRoot
    }
    private fun Rect.at(x: Float, y: Float) = Offset(left + width * x, top + height * y)
    private val density get() = page.density.density

    @Test fun `books stand side by side, narrower than their covers, and a tap opens one`() {
        start(spines = false)
        there(book("Dune"))
        val cover = to(book("Dune"))
        options { tap(named("Spines")) }
        until { to(book("Dune")).width < cover.width / 2 }
        val (circe, dune) = to(book("Circe")) to to(book("Dune"))
        assertEquals("on one board", circe.bottom, dune.bottom, 1f)
        assertEquals("2 dp apart", 2 * density, dune.left - circe.right, 1.5f)
        assertTrue("what you're reading keeps its cover", to(book("Piranesi")).width > cover.width * 0.9f)
        tap(book("Dune by Ana Writer"))
        until { places.stack(Tab.Library).last() == BookKey("book-Dune") }
    }

    @Test fun `their covers' colors are asked for once they show`() {
        service.books = service.books.map { it.copy(ownCoverUrl = "https://covers.example/${it.id}") }
        start(spines = false)
        there(book("Dune"))
        assertTrue(service.asked.none { it == "spineColors" })
        options { tap(named("Spines")) }
        until { service.asked.count { it == "spineColors" } == 1 }
    }

    @Test fun `held, it has the book's menu`() {
        start()
        hold(book("Emma"))
        there(hasText("Remove from library") and hasAnyAncestor(isPopup()))
        page.onNode(hasText("Move in My order…") and hasAnyAncestor(isPopup())).assertExists()
        tap(hasText("Reading now") and hasClickAction() and hasAnyAncestor(isPopup()))
        until { service.books.single { it.id == "Emma" }.status == "reading" }
        until { to(book("Emma")).width > 80 * density }
    }

    @Test fun `a spine has a cloth of its own until its cover's colors come`() {
        val cover = "https://covers.example/dune"
        service.books = service.books.map { if (it.id == "Dune") it.copy(ownCoverUrl = cover) else it }
        service.spines += SpineAnswer(mapOf(cover to SpinePalette("#00ff00", "#ff0000", "#000000")), 0)
        fun green() = to(book("Dune")).let { at ->
            val shown = page.onRoot().captureToImage().toPixelMap()
            val color = shown[(at.left + at.width * 0.3f).toInt(), (at.top + at.height * 0.97f).toInt()]
            color.green > 2 * maxOf(color.red, color.blue)
        }
        start(spines = false)
        there(book("Dune"))
        service.before = { if (it == "spineColors") throw BackendError(null, "offline", "No connection") }
        options { tap(named("Spines")) }
        until { service.asked.any { it == "spineColors" } }
        assertFalse("a cloth of its own until then", green())
        service.before = {}
        options { tap(named("Covers")) }
        options { tap(named("Spines")) }
        until { green() }
    }

    @Test fun `any letters, any length, on a page as narrow as a folded phone's`() {
        wide = 280.dp
        val titles = listOf("海辺のカフカ", "رجال في الشمس", "🐙🐙🐙", "Supercalifragilisticexpialidocious".repeat(6), "The Very Long History of ".repeat(20).trim(), " ", ": A Novel", "—", "I\nII")
        service.books = titles.mapIndexed { i, title -> row(title, "want_to_read", id = "odd $i", author = title).let { it.copy(libraryPlace = i, stackId = if (i < 4) "t1" else null) } }
        service.stacks = mapOf("t1" to "Sand")
        start()
        fun fits(what: SemanticsMatcher) = to(what).let { assertTrue("$it", it.left >= 0 && it.right <= wide.value * density && it.width > 10 * density) }
        there(book("Stack Sand, 4 books"))
        fits(book("Stack Sand, 4 books"))
        for (title in listOf("The Very Long", ": A Novel", "—", "I\nII")) fits(book(title))
        page.onRoot().captureToImage()
    }

    @Test fun `turned while it's open, the rows are as wide as the page`() {
        service.books = List(40) { i -> row("Book $i", "finished", 100.0).let { it.copy(book = it.book.copy(pageCount = 600)) } }
        wide = 280.dp
        start()
        fun onFirst() = page.onAllNodes(hasContentDescription(" by Ana Writer", substring = true)).fetchSemanticsNodes().map { it.boundsInRoot }.let { all -> all.count { it.bottom == all.minOf { one -> one.bottom } } }
        to(book("Book 0 by"))
        val narrow = onFirst()
        wide = 411.dp
        until { to(book("Book 0 by")); onFirst() > narrow }
    }

    @Test fun `turned far down the page, the same books are there`() {
        service.books = List(300) { i -> row("Book $i", "finished", 100.0, updated = "2026-01-01").let { it.copy(readPlace = i, book = it.book.copy(pageCount = 600)) } }
        wide = 280.dp
        val turns = StateRestorationTester(page)
        turns.setContent {
            val now = remember { wide }
            BookWormsTheme { Box(Modifier.width(now)) { MainScreen(service, copiesHere, account, places) {} } }
        }
        there(book("Book 0 by"))
        options { tap(named("Spines")) }
        until { to(book("Book 0 by")).width < 60 * density }
        to(book("Book 200 by"))
        page.onNode(grid).performTouchInput { swipeUp(durationMillis = 2_000) }
        page.waitForIdle()
        fun shown() = page.onAllNodes(hasContentDescription(" by Ana Writer", substring = true)).fetchSemanticsNodes().sortedWith(compareBy({ it.boundsInRoot.bottom }, { it.boundsInRoot.left })).map { it.config[SemanticsProperties.ContentDescription].single() }
        val first = shown().first()
        wide = 411.dp
        turns.emulateSavedInstanceStateRestore()
        until { shown().let { all -> first in all && all.indexOf(first) < 14 } }
    }

    @Test fun `what isn't bound yet shows its covers`() {
        val shelf = SectionView("stack", "Read", "1 book", listOf(Standing(row("Dune", "finished"), null, null)))
        page.setContent {
            BookWormsTheme { LazyVerticalGrid(GridCells.Fixed(3)) { shelves(listOf(shelf), Layout.Spines, ShelfRoom(411.dp, emptyMap(), Density(1f)), CatalogMoves(emptySet(), emptySet(), { null }, {}, {}) { _, _, _ -> }, ShelfDoors({})) } }
        }
        there(book("Dune"))
    }

    @Test fun `as many rows as they need, none past the edge`() {
        service.books = List(60) { i -> row("Book number $i", "finished", 100.0).let { it.copy(book = it.book.copy(pageCount = 200 + 20 * i)) } }
        start()
        val rows = List(60) { i -> to(book("Book number $i by")) }
        val wide = page.onNode(grid).fetchSemanticsNode().boundsInRoot.width
        assertTrue(rows.all { it.left >= 20 * density && it.right <= wide - 20 * density })
        page.onNode(grid).performScrollToNode(book("Book number 0 by"))
        val shown = page.onAllNodes(hasContentDescription("Book number", substring = true)).fetchSemanticsNodes().map { it.boundsInRoot }
        assertTrue("only what's near the screen is laid out", shown.size in 12..59)
        assertTrue(shown.map { it.bottom }.distinct().size > 1)
    }

    @Test fun `a stack stands as its books, no wider than the page, and opens spine-out too`() {
        service.books = List(30) { i -> row("Volume $i", "finished", 100.0).let { it.copy(stackId = "t1", stackPlace = i, book = it.book.copy(pageCount = 900)) } } + row("Emma", "finished")
        service.stacks = mapOf("t1" to "Sand")
        start()
        val stack = to(book("Stack Sand, 30 books"))
        assertTrue(stack.width > 200 * density && stack.right <= page.onNode(grid).fetchSemanticsNode().boundsInRoot.width - 20 * density)
        tap(book("Stack Sand, 30 books"))
        until { places.stack(Tab.Library).last() == StackKey("t1") }
        gone(book("Stack Sand, 30 books"))
        until { to(book("Volume 7 by")).width < 60 * density }
    }

    @Test fun `a book of the series you don't have keeps a place, to open or to add`() {
        val key = Series.key("The Stormlight Archive")
        service.books = listOf(row("The Way of Kings", "finished", 100.0).run { copy(book = book.copy(seriesName = "The Stormlight Archive", seriesPosition = 1.0, seriesCount = 5, series = JsonPrimitive("997"))) })
        service.inSeries = mapOf("997" to (key to listOf(MissingBook("oath", "Oathbringer", null, 3.0))))
        start()
        options { tap(named("Series")) }
        val gap = hasContentDescription("Oathbringer, book 3, not in your library")
        there(gap)
        assertTrue("wide enough for a finger's tip and its words", to(gap).width >= 24 * density)
        there(hasContentDescription("The Way of Kings by Ana Writer, book 1"))
        hold(gap)
        tap(hasText("Want to read") and hasClickAction() and hasAnyAncestor(isPopup()))
        until { service.books.any { it.bookId == "oath" } }
    }

    @Test fun `while picking, a tap picks a spine`() {
        start()
        val dune = to(book("Dune"))
        tap(hasContentDescription("Filter and view"))
        tap(hasText("Select books"))
        there(hasText("None selected"))
        tap(book("Dune"))
        there(hasText("1 selected"))
        page.onNode(book("Dune")).assertIsOn()
        assertEquals("as thick as before", dune.width, to(book("Dune")).width, 1f)
    }

    @Test fun `carried, it goes between two others`() {
        start()
        val emma = to(book("Emma"))
        page.onNode(grid).performTouchInput { down(emma.center) }
        page.mainClock.advanceTimeBy(700)
        page.waitForIdle()
        val circe = page.onNode(book("Circe")).fetchSemanticsNode().boundsInRoot
        page.onNode(grid).performTouchInput { for (step in 1..6) moveTo(emma.center + (circe.at(0.2f, 0.5f) - emma.center) * (step / 6f)) }
        page.waitForIdle()
        page.onNode(grid).performTouchInput { up() }
        until { service.asked.any { it == "orderLibrary Emma,Circe,Dune" } }
        until { to(book("Emma")).left < to(book("Circe")).left }
    }
}
