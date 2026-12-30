package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.StackKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import org.junit.Assert.assertEquals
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

    private fun start(spines: Boolean = true) {
        page.setContent { BookWormsTheme { MainScreen(service, copiesHere, Account(ME, "sam@example.com"), places) {} } }
        there(hasContentDescription("Filter and view"))
        if (spines) options { tap(named("Spines")) }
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
