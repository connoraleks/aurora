package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.TouchInjectionScope
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnySibling
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Books held and carried through the Library, with a finger. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class DraggingScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Piranesi", percent = 40.0)) + listOf("Circe", "Dune", "Emma").mapIndexed { i, title -> row(title, "want_to_read").copy(libraryPlace = i + 1) }
    }
    private val copies = copiesHere()
    private val places = Places().apply { select(Tab.Library) }

    private fun start(first: String = "Circe") {
        page.setContent { BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} } }
        there(book(first))
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()
    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }

    private val grid = hasScrollToNodeAction()
    private fun bounds(what: SemanticsMatcher): Rect {
        there(what)
        return page.onNode(what).fetchSemanticsNode().boundsInRoot
    }

    /** What a finger does on the page, in the screen's own places. */
    private fun finger(does: TouchInjectionScope.() -> Unit) = page.onNode(grid).performTouchInput(does)
    private fun put(at: Offset) = finger { down(at) }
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
        put(bounds(what).center)
        page.mainClock.advanceTimeBy(700)
        page.waitForIdle()
    }

    private fun Rect.at(x: Float, y: Float) = Offset(left + width * x, top + height * y)

    /** Picks [title] up and lets it go there. */
    private fun carry(title: String, to: () -> Offset) {
        holding(book(title))
        move(to())
        lift()
    }

    private fun changes(part: String) = service.asked.filter { it.startsWith(part) }
    private fun note(words: String) = there(hasText(words))
    private fun section(name: String) = isHeading() and hasText(name)

    // Where it lands

    @Test fun `before or after another book of its shelf`() {
        start()
        carry("Emma") { bounds(book("Circe")).at(0.1f, 0.4f) }
        until { changes("orderLibrary") == listOf("orderLibrary Emma,Circe,Dune") }
        until { bounds(book("Emma")).left < bounds(book("Circe")).left }
        carry("Emma") { bounds(book("Dune")).at(0.9f, 0.4f) }
        until { changes("orderLibrary").last() == "orderLibrary Circe,Dune,Emma" }
        assertEquals("no page was opened", 1, places.stack(Tab.Library).size)
    }

    @Test fun `on the middle of another it stacks, and on a stack it joins`() {
        service.books += row("Maus", "want_to_read").copy(libraryPlace = 4)
        start()
        carry("Emma") { bounds(book("Circe")).at(0.5f, 0.4f) }
        note("Stacked 2 books")
        assertTrue(changes("stackBooks").single().startsWith("stackBooks Circe,Emma"))
        carry("Dune") { bounds(book("2 books")).at(0.2f, 0.4f) }
        note("Added to the stack")
        there(book("3 books"))
        carry("Piranesi") { bounds(book("3 books")).at(0.5f, 0.4f) }
        note("Stacks hold books with one status, like all Read.")
    }

    @Test fun `on another section it moves there, with an Undo`() {
        start()
        carry("Circe") { bounds(section("Reading now")).center }
        note("Moved to Reading now")
        assertEquals(listOf("setStatus Circe reading"), changes("setStatus"))
        tap(hasText("Undo"))
        until { service.books.single { it.id == "Circe" }.status == "want_to_read" }
    }

    @Test fun `the empty end of a row belongs to its shelf`() {
        start()
        carry("Circe") { bounds(book("Piranesi")).run { Offset(left + width * 2.5f, center.y) } }
        note("Moved to Reading now")
    }

    @Test fun `on Read it asks which day`() {
        service.books = listOf(row("Circe", "want_to_read"), row("Hild", "finished", 100.0, finished = "2025-02-01"))
        start()
        carry("Circe") { bounds(section("Read")).center }
        there(hasText("Read it before"))
        assertEquals(emptyList<String>(), changes("setStatus"))
    }

    @Test fun `your shelves come to the top, and one takes it`() {
        service.mine = listOf(MyShelf("s1", "Cozy", null, listOf("Dune")), MyShelf("s2", "Rain", null, emptyList()))
        start()
        there(book("Circe"))
        page.onNode(hasText("Add to")).assertDoesNotExist()
        holding(book("Circe"))
        move(bounds(book("Circe")).center + Offset(0f, -100f))
        there(hasText("Add to"))
        move(bounds(hasText("Cozy")).center)
        lift()
        note("Added to Cozy")
        gone(hasText("Add to"))
        assertEquals(setOf("Dune", "Circe"), service.mine[0].books.toSet())
        carry("Dune") { move(bounds(book("Dune")).center + Offset(0f, -100f)); bounds(hasText("Cozy")).center }
        note("Already on Cozy")
    }

    @Test fun `in another order it goes back, and one tap puts it there`() {
        start()
        tap(hasContentDescription("Filter and view"))
        tap(hasText("Title"))
        tap(hasClickAction() and (hasContentDescription("Close") or hasText("Close")))
        gone(hasText("Show as"))
        there(book("Circe"))
        carry("Emma") { bounds(book("Circe")).at(0.1f, 0.4f) }
        tap(hasText("Use My order") and hasAnySibling(hasText("so it went back", substring = true)))
        note("Now in My order")
        assertEquals(listOf("orderLibrary Emma,Circe,Dune"), changes("orderLibrary"))
    }

    @Test fun `in a list a book lands above, below or on another`() {
        start()
        tap(hasContentDescription("Filter and view"))
        tap(hasText("List"))
        tap(hasClickAction() and (hasContentDescription("Close") or hasText("Close")))
        gone(hasText("Show as"))
        val line = { title: String -> hasText(title) and hasClickAction() }
        there(line("Emma"))
        holding(line("Emma"))
        move(bounds(line("Circe")).at(0.5f, 0.1f))
        lift()
        until { changes("orderLibrary") == listOf("orderLibrary Emma,Circe,Dune") }
        until { bounds(line("Emma")).top < bounds(line("Circe")).top }
        holding(line("Dune"))
        move(bounds(line("Circe")).at(0.5f, 0.5f))
        lift()
        note("Stacked 2 books")
    }

    // What isn't carrying

    @Test fun `holding still opens the menu, and moving on closes it`() {
        start()
        holding(book("Circe"))
        there(hasText("Log progress") and hasAnyAncestor(isPopup()))
        lift()
        there(hasText("Log progress") and hasAnyAncestor(isPopup()))
        assertEquals(1, places.stack(Tab.Library).size)
    }

    @Test fun `once it's carried the menu is gone, and doesn't come back`() {
        start()
        holding(book("Circe"))
        there(hasText("Log progress"))
        move(bounds(book("Circe")).center + Offset(0f, -60f))
        gone(hasText("Log progress"))
        move(bounds(book("Circe")).center)
        lift()
        page.onNode(hasText("Log progress")).assertDoesNotExist()
        assertEquals("on itself it does nothing", emptyList<String>(), changes("orderLibrary") + changes("stackBooks") + changes("setStatus"))
        assertEquals(1, places.stack(Tab.Library).size)
    }

    @Test fun `a tap opens the book, and a swipe scrolls, also after a drag`() {
        service.books += List(12) { row("Later $it", "want_to_read").copy(libraryPlace = 10 + it) }
        start()
        carry("Emma") { bounds(book("Circe")).at(0.1f, 0.4f) }
        until { changes("orderLibrary").size == 1 }
        val before = bounds(book("Circe")).top
        put(bounds(book("Circe")).center)
        move(bounds(book("Circe")).center + Offset(0f, -300f))
        lift()
        assertTrue(bounds(book("Circe")).top < before - 100)
        assertEquals(1, changes("orderLibrary").size)
        put(bounds(book("Dune")).center)
        lift()
        until { places.stack(Tab.Library).last() == BookKey("book-Dune") }
    }

    @Test fun `when the phone takes the touch away nothing moves`() {
        start()
        holding(book("Circe"))
        move(bounds(section("Reading now")).center)
        finger { cancel() }
        page.waitForIdle()
        assertEquals(emptyList<String>(), changes("setStatus"))
        // And the next one works.
        carry("Circe") { bounds(section("Reading now")).center }
        note("Moved to Reading now")
    }

    @Test fun `while you're picking nothing is carried`() {
        start()
        tap(hasContentDescription("Filter and view"))
        tap(hasText("Select books"))
        there(hasText("None selected"))
        val from = bounds(hasContentDescription("Emma", substring = true)).center
        val to = bounds(section("Reading now")).center
        put(from)
        page.mainClock.advanceTimeBy(700)
        move(to)
        lift()
        assertEquals(emptyList<String>(), changes("setStatus") + changes("orderLibrary"))
    }

    // Further than the screen

    @Test fun `at the bottom the page goes on, and the book lands there`() {
        service.books += List(40) { row("Later $it", "want_to_read").copy(libraryPlace = 10 + it) }
        start()
        holding(book("Circe"))
        val low = bounds(grid).bottom - 260f
        move(Offset(bounds(book("Circe")).center.x, low))
        until { page.onAllNodes(book("Later 39")).fetchSemanticsNodes().isNotEmpty() }
        page.onNode(book("Circe")).assertDoesNotExist()
        move(bounds(book("Later 39")).at(0.9f, 0.4f))
        lift()
        until { changes("orderLibrary").singleOrNull()?.endsWith("Later 39,Circe") == true }
    }

    @Test fun `up again too`() {
        service.books += List(40) { row("Later $it", "want_to_read").copy(libraryPlace = 10 + it) }
        start()
        page.onNode(grid).performScrollToNode(book("Later 39"))
        holding(book("Later 36"))
        move(Offset(bounds(book("Later 36")).center.x, 30f))
        until { page.onAllNodes(section("Reading now")).fetchSemanticsNodes().isNotEmpty() }
        move(bounds(section("Reading now")).center)
        lift()
        note("Moved to Reading now")
    }

    @Test fun `what changed meanwhile doesn't trip it`() {
        // An earlier change is still saving. Its answer gets lost, so your books are asked for again.
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("setStatus Dune")) {
                answer.await()
                throw BackendError(null, "offline", "")
            }
        }
        start()
        carry("Dune") { bounds(section("Reading now")).center }
        holding(book("Circe"))
        move(bounds(book("Emma")).at(0.9f, 0.4f))
        service.books = service.books.filter { it.id != "Emma" && it.id != "Circe" }
        answer.complete(Unit)
        gone(book("Emma"))
        service.asked.clear()
        move(bounds(book("Dune")).at(0.9f, 0.4f))
        lift()
        page.waitForIdle()
        assertEquals(emptyList<String>(), service.asked)
    }

    @Test @Config(qualifiers = "w411dp-h891dp-xhdpi", fontScale = 2f)
    fun `at the largest text the shelves still stand one beside the other, and more come at the end`() {
        service.mine = List(6) { MyShelf("s$it", "A shelf called $it", null, emptyList()) }
        start()
        holding(book("Circe"))
        move(bounds(book("Circe")).center + Offset(0f, -60f))
        val bar = bounds(hasText("A shelf called 0"))
        move(Offset(bounds(grid).right - 50f, bar.center.y))
        until { page.onAllNodes(hasText("A shelf called 5")).fetchSemanticsNodes().singleOrNull()?.boundsInRoot?.let { it.width > 0 && it.right <= bounds(grid).right } == true }
        move(bounds(hasText("A shelf called 5")).center)
        lift()
        note("Added to A shelf called 5")
    }

    @Test @Config(qualifiers = "w1280dp-h800dp-land-xhdpi")
    fun `on a tablet too`() {
        start()
        carry("Emma") { bounds(book("Circe")).at(0.1f, 0.4f) }
        until { changes("orderLibrary") == listOf("orderLibrary Emma,Circe,Dune") }
    }
}
