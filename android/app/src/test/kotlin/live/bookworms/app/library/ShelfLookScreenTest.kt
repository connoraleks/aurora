package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelected
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CompletableDeferred
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.EdgeLabel
import live.bookworms.app.design.ShelfFace
import live.bookworms.app.design.ShelfStyles
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.MissingBook
import live.bookworms.rules.SecondLine
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLabel
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The Library's shelves in the style you picked. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w600dp-h1200dp-xhdpi")
class ShelfLookScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        fun inSeries(title: String, place: Double) = row(title, "finished", rating = 8, finished = "2026-08-01").let { it.copy(book = it.book.copy(seriesName = "Long Road", seriesPosition = place, seriesCount = 3, series = JsonPrimitive("9"))) }
        books = listOf(row("Piranesi", percent = 40.0), inSeries("The Tower", 1.0), row("Salt", "finished", finished = "2026-02-01").copy(stackId = "t1"), row("Fog", "finished", finished = "2025-02-01").copy(stackId = "t1"))
        stacks = mapOf("t1" to "Rainy days")
        inSeries = mapOf("9" to (Series.key("Long Road") to listOf(MissingBook("glass", "Glass", null, 2.0), MissingBook("wolves", "Wolves", null, 3.0))))
    }
    private val places = Places().apply { select(Tab.Library) }
    private val account = Account(ME, "sam@example.com")
    private val copies = copiesHere()
    private var wide by mutableStateOf(411.dp)

    private fun start(look: ShelfLook = ShelfLook()) {
        service.built = look
        page.setContent { BookWormsTheme { Box(Modifier.width(wide)) { MainScreen(service, copies, account, places) {} } } }
        there(book("Piranesi"))
        until { "shelfLook" in service.asked }
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun named(name: String) = hasClickAction() and (hasContentDescription(name) or hasText(name))
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()
    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun options(pick: () -> Unit) {
        tap(hasContentDescription("Filter and view"))
        there(hasText("Show as"))
        pick()
        tap(named("Close"))
        gone(hasText("Show as"))
    }
    private fun arrange(by: String) = options { tap(hasText(by, substring = true) and hasClickAction()) }
    private val tiles = hasClickAction() and (hasContentDescription(" by ", substring = true) or hasContentDescription("Stack ", substring = true))
    private fun bounds(what: SemanticsMatcher): Rect {
        page.onNode(hasScrollToNodeAction()).performScrollToNode(what)
        return page.onNode(what).fetchSemanticsNode().boundsInRoot
    }

    @Test fun `books on a shelf are as tall as each other at every width`() {
        start(ShelfLook(ShelfStyle.Oak, ShelfBack.Wood))
        there(book("Stack Rainy days"))
        for (width in 405..420) {
            wide = width.dp
            page.waitForIdle()
            assertEquals("$width wide", bounds(book("The Tower")).height, bounds(book("Stack Rainy days")).height, 0.01f)
        }
    }

    @Test fun `TalkBack says each book once, and nothing of the boards`() {
        start(ShelfLook(ShelfStyle.Glass, edge = ShelfEdge.Labels))
        there(book("Stack Rainy days"))
        assertEquals(
            listOf("Piranesi by Ana Writer, 40%", "The Tower by Ana Writer, 4 stars", "Stack Rainy days, 2 books, read 2025–26"),
            page.onAllNodes(tiles).fetchSemanticsNodes().flatMap { it.config[SemanticsProperties.ContentDescription] },
        )
    }

    // Changing it

    private fun openOptions() {
        tap(hasContentDescription("Filter and view"))
        there(hasText("Show as"))
    }
    private val asked get() = service.asked.filter { it.startsWith("saveShelf") }
    private fun picked(name: String) = named(name) and isSelected()

    @Test fun `a tap on a style changes the shelves behind the options`() {
        start()
        val plain = bounds(book("The Tower")).height
        openOptions()
        there(picked("None"))
        tap(named("Walnut"))
        there(picked("Walnut"))
        tap(named("Close"))
        gone(hasText("Show as"))
        until { bounds(book("The Tower")).height != plain }
        assertEquals(listOf("saveShelfStyle walnut"), asked)
    }

    @Test fun `a style that can't be saved goes back, and says so there`() {
        start()
        openOptions()
        service.before = { if (it.startsWith("saveShelfStyle")) throw BackendError(500, "x", "No") }
        tap(named("Oak"))
        there(hasText("Couldn't change your shelves. Try again."))
        there(picked("None"))
    }

    @Test fun `why it went back is only said until the options close`() {
        fun fails() {
            tap(named("Oak"))
            there(hasText("Couldn't change your shelves. Try again."))
        }
        start()
        openOptions()
        service.before = { if (it.startsWith("saveShelfStyle")) throw BackendError(500, "x", "No") }
        fails()
        tap(named("Close"))
        gone(hasText("Show as"))
        openOptions()
        there(named("Oak"))
        page.onNodeWithText("Couldn't change your shelves. Try again.").assertDoesNotExist()
        fails()
        tap(hasText("Bookcase look", substring = true) and hasClickAction())
        gone(hasText("Show as"))
        there(hasText("Shelf style"))
        tap(named("Cancel"))
        gone(hasText("Shelf style"))
        openOptions()
        there(named("Oak"))
        page.onNodeWithText("Couldn't change your shelves. Try again.").assertDoesNotExist()
    }

    @Test fun `a list has no boards to change, but Bookcase look is there`() {
        start()
        openOptions()
        there(named("Oak"))
        tap(named("List"))
        gone(named("Oak"))
        there(hasText("Bookcase look", substring = true) and hasClickAction())
    }

    private fun openLook() {
        openOptions()
        tap(hasText("Bookcase look", substring = true) and hasClickAction())
        gone(hasText("Show as"))
        there(hasText("Shelf style"))
    }

    @Test fun `edge and back come with a style, and all three are saved at once`() {
        start()
        openLook()
        assertTrue(page.onAllNodes(hasText("Shelf edge")).fetchSemanticsNodes().isEmpty())
        tap(named("Oak"))
        tap(named("Thin with names"))
        tap(named("Wood"))
        assertEquals("nothing before Save", emptyList<String>(), asked)
        tap(named("Save"))
        gone(hasText("Shelf style"))
        assertEquals(listOf("saveShelfLook oak wood names"), asked)
        assertEquals(ShelfLook(ShelfStyle.Oak, ShelfBack.Wood, ShelfEdge.Names), service.built)
    }

    @Test fun `what can't be saved stays in the sheet`() {
        start(ShelfLook(ShelfStyle.Oak))
        openLook()
        tap(named("Glass"))
        service.before = { if (it.startsWith("saveShelfLook")) throw BackendError(500, "x", "No") }
        tap(named("Save"))
        there(hasText(BookActions.DIDNT_SAVE))
        there(picked("Glass"))
        service.before = {}
        tap(named("Save"))
        gone(hasText("Shelf style"))
        assertEquals(ShelfStyle.Glass, service.built.style)
    }

    @Config(qualifiers = "w360dp-h480dp-xhdpi")
    @Test fun `why it can't be saved shows wherever you are in the sheet`() {
        wide = 360.dp
        start(ShelfLook(ShelfStyle.Oak))
        openLook()
        there(named("Wood"))
        page.onNode(named("Wood")).performScrollTo().assertIsDisplayed()
        tap(named("Wood"))
        service.before = { if (it.startsWith("saveShelfLook")) throw BackendError(500, "x", "No") }
        tap(named("Save"))
        there(hasText(BookActions.DIDNT_SAVE))
        page.waitForIdle()
        page.onNodeWithText(BookActions.DIDNT_SAVE).assertIsDisplayed()
    }

    @Test fun `nothing can be changed while it's being saved`() {
        val answer = CompletableDeferred<Unit>()
        start(ShelfLook(ShelfStyle.Oak))
        openLook()
        tap(named("Walnut"))
        tap(named("Thin with names"))
        service.before = { if (it.startsWith("saveShelfLook")) answer.await() }
        tap(named("Save"))
        until { asked.isNotEmpty() }
        for (choice in listOf("Glass", "Labels", "Wood")) page.onNode(named(choice)).assertIsNotEnabled()
        answer.complete(Unit)
        gone(hasText("Shelf style"))
        assertEquals(ShelfLook(ShelfStyle.Walnut, edge = ShelfEdge.Names), service.built)
    }

    @Test fun `closing it with changes asks first`() {
        start(ShelfLook(ShelfStyle.Oak))
        openLook()
        tap(named("Glass"))
        tap(named("Cancel"))
        there(hasText("Save your changes?"))
        tap(named("Keep editing"))
        there(picked("Glass"))
        tap(named("Oak"))
        tap(named("Cancel"))
        gone(hasText("Shelf style"))
        assertEquals("back to how it was, there's nothing to ask", emptyList<String>(), asked)
    }

    @Test fun `the question can save them too`() {
        start(ShelfLook(ShelfStyle.Oak))
        openLook()
        tap(named("Glass"))
        tap(named("Cancel"))
        there(hasText("Save your changes?"))
        tap(named("Save") and hasAnyAncestor(hasAnyDescendant(hasText("Save your changes?"))))
        gone(hasText("Shelf style"))
        assertEquals(listOf("saveShelfLook glass blur labels"), asked)
    }

    @Test fun `changes are still there when the phone was turned`() {
        service.built = ShelfLook(ShelfStyle.Oak)
        val turned = StateRestorationTester(page)
        turned.setContent { BookWormsTheme { MainScreen(service, copies, account, places) {} } }
        there(book("Piranesi"))
        openLook()
        there(picked("Oak"))
        tap(named("Glass"))
        there(picked("Glass"))
        turned.emulateSavedInstanceStateRestore()
        there(picked("Glass"))
    }

    private fun shown(width: Int, text: Float, what: @Composable () -> Unit) = page.setContent {
        BookWormsTheme { CompositionLocalProvider(LocalDensity provides Density(2f, text)) { Box(Modifier.width(width.dp)) { what() } } }
    }
    private fun label(width: Int, text: Float) = shown(width, text) { EdgeLabel(ShelfLabel(null, "Rainy days", SecondLine.Text("3 books"), "2025–26"), ShelfFace.of(ShelfLook(ShelfStyle.Oak), text)!!, whole = true) }

    private fun laid(text: String): TextLayoutResult {
        val laid = mutableListOf<TextLayoutResult>()
        val _ = page.onNode(hasText(text), useUnmergedTree = true).assertIsDisplayed().fetchSemanticsNode().config[SemanticsActions.GetTextLayoutResult].action!!(laid)
        return laid.single()
    }
    private fun cut(text: String) = laid(text).let { it.multiParagraph.intrinsics.maxIntrinsicWidth > it.size.width + 1 }

    @Test fun `a stack's label has its years at the end`() {
        label(120, 1f)
        assertFalse(cut("3 books"))
        assertEquals(2 * 114f, page.onNode(hasText("2025–26")).fetchSemanticsNode().boundsInRoot.right, 1f)
    }

    @Test fun `a book's label keeps its year, and a long author ends in dots`() {
        shown(97, 1f) { EdgeLabel(ShelfLabel(null, "A Wizard of Earthsea", SecondLine.Text("Ursula K. Le Guin"), "2025"), ShelfFace.of(ShelfLook(ShelfStyle.Oak), 1f)!!) }
        page.onNode(hasText("2025")).assertIsDisplayed()
        assertFalse(cut("2025"))
        val (author, year) = listOf("Ursula K. Le Guin", "2025").map { page.onNode(hasText(it)).fetchSemanticsNode().boundsInRoot }
        assertTrue("$author beside $year", author.right <= year.left)
        assertTrue("it ends in dots", laid("Ursula K. Le Guin").let { it.isLineEllipsized(0) })
    }

    @Test fun `the names of the styles stay whole when text is a little larger`() {
        var text by mutableStateOf(1f)
        page.setContent { BookWormsTheme { CompositionLocalProvider(LocalDensity provides Density(2f, text)) { Box(Modifier.width(312.dp)) { ShelfStyles(ShelfStyle.Oak, across = 5) {} } } } }
        for (size in listOf(1f, 1.15f, 1.3f, 1.8f, 2f)) {
            text = size
            page.waitForIdle()
            for (style in ShelfStyle.entries) assertEquals("${style.label} at $size", 1, laid(style.label).lineCount)
        }
    }

    @Test fun `a number and a year fit under a cover at any text size`() {
        shown(97, 2f) { Note("#10 · 2025") }
        assertFalse(cut("#10 · 2025"))
    }

    @Test fun `the years make way for how many there are`() {
        label(100, 1.6f)
        assertFalse(cut("3 books"))
        page.onNode(hasText("2025–26")).assertIsNotDisplayed()
    }
}
