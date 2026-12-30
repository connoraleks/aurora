package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.LayoutDirection
import kotlin.math.abs
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Keepsake
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Keepsakes held and carried through the Library, with a finger. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h1200dp-xhdpi")
class KeepsakeDragTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    /** The cat stands beside Piranesi, and the plant after Emma, alone in its row. */
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Piranesi", percent = 40.0)) + listOf("Circe", "Dune", "Emma").mapIndexed { i, title -> row(title, "want_to_read").copy(libraryPlace = i + 1) }
        built = ShelfLook(ShelfStyle.Oak, keepsakes = listOf(Keepsake.Cat, Keepsake.Plant))
    }
    private val places = Places().apply { select(Tab.Library) }
    private val copies = copiesHere()
    private val cat = hasContentDescription("Cat, a keepsake from the", substring = true)
    private val plant = hasContentDescription("Plant, a keepsake from the", substring = true)

    private fun start(direction: () -> LayoutDirection = { LayoutDirection.Ltr }) {
        page.setContent { BookWormsTheme { CompositionLocalProvider(LocalLayoutDirection provides direction()) { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} } } }
        there(book("Piranesi"))
        there(cat)
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()
    private fun section(name: String) = isHeading() and hasText(name)
    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun show(layout: String) {
        tap(hasContentDescription("Filter and view"))
        tap(hasText(layout) and hasClickAction())
        tap(hasClickAction() and (hasContentDescription("Close") or hasText("Close")))
        gone(hasText("Show as"))
    }

    private val grid = hasScrollToNodeAction()
    private fun bounds(what: SemanticsMatcher): Rect {
        there(what)
        return page.onNode(what).fetchSemanticsNode().boundsInRoot
    }
    private fun Rect.at(x: Float, y: Float) = Offset(left + width * x, top + height * y)
    private fun finger(does: TouchInjectionScope.() -> Unit) = page.onNode(grid).performTouchInput(does)
    private fun move(to: Offset) {
        // In steps, as a finger does.
        finger { val from = currentPosition()!!; for (step in 1..6) moveTo(from + (to - from) * (step / 6f)) }
        page.waitForIdle()
    }
    private fun lift() {
        finger { up() }
        page.waitForIdle()
    }
    private fun holding(what: SemanticsMatcher) {
        val at = bounds(what).at(0.5f, 0.6f)
        finger { down(at) }
        page.mainClock.advanceTimeBy(700)
        page.waitForIdle()
    }
    private fun carry(what: SemanticsMatcher, to: () -> Offset) {
        holding(what)
        move(to())
        lift()
    }
    private val sent get() = service.asked.filter { it.startsWith("moveKeepsake") }
    private fun sends(what: String) = until { sent.lastOrNull() == "moveKeepsake $what" }

    @Test fun `between any two books`() {
        start()
        carry(plant) { bounds(book("Dune")).at(0.1f, 0.4f) }
        sends("plant want_to_read dune")
        until { bounds(plant).run { left > bounds(book("Circe")).left && right < bounds(book("Dune")).right } }
        carry(plant) { bounds(book("Dune")).at(0.9f, 0.4f) }
        sends("plant want_to_read emma")
        page.onNode(hasText("moved to", substring = true)).assertDoesNotExist()
        assertEquals("nothing else was done", 1, places.stack(Tab.Library).size)
    }

    @Test fun `on a shelf's name it goes to its end`() {
        start()
        carry(cat) { bounds(section("Want to read")).center }
        sends("cat want_to_read 2.0")
        until { bounds(cat).left > bounds(plant).left && bounds(cat).bottom == bounds(plant).bottom }
    }

    @Test fun `on a folded shelf too`() {
        start()
        tap(section("Want to read"))
        gone(plant)
        carry(cat) { bounds(section("Want to read")).center }
        sends("cat want_to_read 2.0")
        gone(cat)
    }

    @Test fun `the empty end of a row belongs to its last one`() {
        start()
        carry(plant) { bounds(cat).run { Offset(left + width * 1.6f, center.y) } }
        sends("plant reading 1.0")
        carry(plant) { bounds(cat).at(0.1f, 0.5f) }
        sends("plant reading -1.0")
    }

    @Test fun `before a stack, it stands before its first book`() {
        service.books += listOf("Maus", "Nox").mapIndexed { i, title -> row(title, "want_to_read").copy(libraryPlace = 9 + i, stackId = "t1") }
        service.stacks = mapOf("t1" to "Rainy days")
        start()
        val stack = book("Stack Rainy days")
        there(stack)
        carry(cat) { bounds(stack).at(0.2f, 0.4f) }
        sends("cat want_to_read maus")
        until { bounds(cat).left < bounds(stack).left }
    }

    @Test fun `where it stood already nothing is sent`() {
        start()
        carry(plant) { bounds(plant).at(0.9f, 0.6f) + Offset(0f, 5f) }
        carry(plant) { bounds(section("Want to read")).center }
        assertEquals(emptyList<String>(), sent)
        page.onNode(plant).assertExists()
    }

    @Test fun `holding still opens its menu, and moving on closes it`() {
        start()
        holding(cat)
        there(hasText("Put away"))
        move(bounds(cat).center + Offset(0f, 160f))
        gone(hasText("Put away"))
        lift()
        page.onNode(hasText("Put away")).assertDoesNotExist()
    }

    @Test fun `your shelves' names don't come up for one`() {
        service.mine = listOf(MyShelf("s1", "Cozy", null, listOf("Dune")))
        start()
        holding(cat)
        move(bounds(cat).center + Offset(0f, 160f))
        page.onNode(hasText("Add to")).assertDoesNotExist()
        lift()
        holding(book("Dune"))
        move(bounds(book("Dune")).center + Offset(0f, -100f))
        there(hasText("Add to"))
        lift()
    }

    @Test fun `a book on one is a book on its shelf`() {
        start()
        carry(book("Circe")) { bounds(cat).center }
        there(hasText("Moved to Reading now"))
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `what can't be saved goes back, and says so`() {
        start()
        val at = bounds(plant)
        service.before = { if (it.startsWith("moveKeepsake")) throw BackendError(500, "x", "No") }
        carry(plant) { bounds(book("Piranesi")).at(0.1f, 0.4f) }
        there(hasText("Couldn't move the plant."))
        tap(hasText("OK"))
        until { bounds(plant) == at }
    }

    @Test fun `among spines`() {
        start()
        show("Spines")
        until { bounds(book("Dune")).run { height > 3 * width } }
        carry(cat) { bounds(book("Dune")).at(0.2f, 0.5f) }
        sends("cat want_to_read dune")
        until { bounds(cat).run { left > bounds(book("Circe")).left && right <= bounds(book("Dune")).left } }
        carry(plant) { bounds(book("Dune")).at(0.8f, 0.5f) }
        sends("plant want_to_read emma")
    }

    @Test fun `further than the screen`() {
        service.books += List(40) { row("Later $it", "want_to_read").copy(libraryPlace = 10 + it) }
        start()
        holding(cat)
        move(Offset(bounds(cat).center.x, bounds(grid).bottom - 260f))
        until { page.onAllNodes(book("Later 39")).fetchSemanticsNodes().isNotEmpty() }
        move(bounds(book("Later 39")).at(0.1f, 0.4f))
        lift()
        sends("cat want_to_read later 39")
    }

    @Test fun `what you carry is under your finger, from right to left too`() {
        var direction by mutableStateOf(LayoutDirection.Ltr)
        start { direction }
        for (way in LayoutDirection.entries) {
            direction = way
            page.waitForIdle()
            val to = bounds(section("Want to read")).at(0.3f, 0.5f)
            for (one in listOf(plant, book("Dune"))) {
                holding(one)
                move(to)
                assertTrue("$way", bounds(hasTestTag("carried")).run { to.x in left..right && abs(to.x - center.x) < 2 })
                finger { cancel() }
            }
        }
    }

    @Test fun `from right to left, before is on the right`() {
        start { LayoutDirection.Rtl }
        carry(plant) { bounds(book("Dune")).at(0.9f, 0.4f) }
        sends("plant want_to_read dune")
        until { bounds(plant).run { left > bounds(book("Dune")).left && right < bounds(book("Circe")).right } }
        carry(plant) { bounds(cat).run { Offset(left - width * 0.6f, center.y) } }
        sends("plant reading 1.0")
        carry(book("Emma")) { bounds(book("Circe")).at(0.9f, 0.4f) }
        until { service.asked.lastOrNull { it.startsWith("orderLibrary") } == "orderLibrary Emma,Circe,Dune" }
    }
}
