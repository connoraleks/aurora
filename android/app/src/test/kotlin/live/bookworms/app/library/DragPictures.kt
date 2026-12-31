package live.bookworms.app.library

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.LayoutDirection
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.StackKey
import live.bookworms.app.shell.Tab
import live.bookworms.rules.Keepsake
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** A book in the air, and where it would go. */
@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class DragPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(
            row("The Lantern Keeper", percent = 42.0, author = "Mara Ellison"), row("Hollow Pines", percent = 12.0, author = "R. J. Okafor"),
            row("The Quiet Tide", "want_to_read", author = "Ines Moreau"), row("Violet Hour", "want_to_read", author = "A. K. Lindqvist"), row("A Map of Rain", "want_to_read", author = "Sol Vega"),
            row("Paper Boats", "want_to_read", author = "Lin Moreau"),
        ).mapIndexed { i, book -> book.copy(libraryPlace = i) }
        mine = listOf("Rainy days", "Loaned out", "For the summer").mapIndexed { i, name -> MyShelf("s$i", name, null, emptyList()) }
    }
    private val copies = copiesHere()
    private var inList = false

    private fun places(open: StackKey? = null) = Places().apply { if (open == null) select(Tab.Library) else open(open) }

    private fun draw(name: String, layout: Layout = Layout.Covers, carried: String = "Paper Boats", open: StackKey? = null, mirrored: Boolean = false, to: ComposeUiTest.() -> Offset) {
        inList = layout == Layout.List && open == null
        runBlocking {
            val shelf = ShelfModel(service, copies, ME) { 0 }
            LibraryModel(service, shelf, TagStore(service, copies, ME), MutableStateFlow(null), MutableStateFlow(null), copies, ME).show(layout)
            copies.remove(ME, "nothing")
        }
        picture(name, until = book(carried), then = {
            // The stack's name comes after its books, and moves them down.
            if (open != null) at(hasText("By the sea"))
            val from = at(book(carried)).center
            val page = onNode(hasScrollToNodeAction())
            page.performTouchInput { down(from) }
            mainClock.advanceTimeBy(700)
            waitForIdle()
            page.performTouchInput { moveTo(from + Offset(0f, -60f)) }
            waitForIdle()
            val there = to()
            page.performTouchInput { moveTo(there) }
            waitForIdle()
        }) {
            CompositionLocalProvider(LocalLayoutDirection provides if (mirrored) LayoutDirection.Rtl else LayoutDirection.Ltr) { MainScreen(service, copies, Account(ME, "sam@example.com"), remember { places(open) }) {} }
        }
    }

    private fun book(title: String) = if (inList) hasText(title) and hasClickAction() else hasContentDescription(title, substring = true) and hasClickAction()
    private fun ComposeUiTest.at(what: SemanticsMatcher): Rect = also { waitUntil(timeoutMillis = 5_000) { onAllNodes(what).fetchSemanticsNodes().isNotEmpty() } }.onNode(what).fetchSemanticsNode().boundsInRoot
    private fun Rect.share(x: Float, y: Float) = Offset(left + width * x, top + height * y)

    @Test fun `beside a book`() = draw("drag-beside") { at(book("Violet Hour")).share(0.1f, 0.5f) }
    @Test fun `beside a spine`() = draw("drag-spines", Layout.Spines) { at(book("Violet Hour")).share(0.2f, 0.4f) }
    @Test fun `onto a book`() = draw("drag-stack", carried = "A Map of Rain") { at(book("The Quiet Tide")).share(0.5f, 0.45f) }
    @Test fun `to another section`() = draw("drag-section", carried = "The Quiet Tide") { at(book("Hollow Pines")).center }
    @Test fun `onto a shelf`() = draw("drag-shelf", carried = "The Quiet Tide") { at(hasText("Loaned out")).center }
    @Test fun `out of a stack`() {
        service.books = service.books.mapIndexed { i, book -> if (book.status == "want_to_read") book.copy(stackId = "t1", stackPlace = i) else book }
        service.stacks = mapOf("t1" to "By the sea")
        draw("drag-out", carried = "Violet Hour", open = StackKey("t1")) { at(hasText("Take out of the stack")).center }
    }

    @Test fun `a spine out of a stack`() {
        service.books = service.books.mapIndexed { i, book -> if (book.status == "want_to_read") book.copy(stackId = "t1", stackPlace = i) else book }
        service.stacks = mapOf("t1" to "By the sea")
        draw("drag-spines-out", Layout.Spines, "Violet Hour", StackKey("t1")) { at(hasText("Take out of the stack")).center }
    }

    @Test fun `without dragging`() = picture("move-in-order", until = book("Paper Boats"), then = {
        onNode(book("Paper Boats")).performSemanticsAction(SemanticsActions.OnLongClick)
        waitForIdle()
        onNode(hasText("Move in My order…")).performSemanticsAction(SemanticsActions.OnClick)
    }) { MainScreen(service, copies, Account(ME, "sam@example.com"), remember { places() }) {} }

    private fun keepsake(name: String, layout: Layout = Layout.Covers, mirrored: Boolean = false, to: ComposeUiTest.() -> Offset) {
        service.built = ShelfLook(ShelfStyle.Oak, keepsakes = listOf(Keepsake.Plant))
        draw(name, layout, "Plant", mirrored = mirrored, to = to)
    }

    @Test fun `a keepsake beside a book`() = keepsake("drag-keepsake") { at(book("Violet Hour")).share(0.1f, 0.5f) }
    @Test fun `from right to left`() = keepsake("drag-keepsake-mirrored", mirrored = true) { at(book("Violet Hour")).share(0.9f, 0.5f) }
    @Test fun `a keepsake beside a spine`() = keepsake("drag-keepsake-spines", Layout.Spines) { at(book("Violet Hour")).share(0.2f, 0.4f) }
    @Test fun `a keepsake to the end of a shelf`() = keepsake("drag-keepsake-end") { at(isHeading() and hasText("Want to read")).center }

    @Test fun `beside a book in a list`() = draw("drag-list", Layout.List, "Hollow Pines") { at(book("The Lantern Keeper")).share(0.5f, 0.1f) }
}
