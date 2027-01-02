package live.bookworms.app.book

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.size
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.map
import live.bookworms.app.auth.keyboard
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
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

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class TagsRowTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Dune", "reading", 20.0, id = "c1"), row("Emma", "want_to_read", id = "c2"), row("Circe", "want_to_read", id = "c3"))
        book = BookRow("book-c1", "Dune", authors = listOf("Ana Writer"))
        tags = mapOf("c1" to listOf("beach"), "c2" to listOf("Mom's", "beach"), "c3" to listOf("Mom's"))
    }
    private val copies = copiesHere()
    private val places = Places()

    private fun show() {
        places.open(BookKey("book-c1"))
        page.setContent { BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} } }
        there(row)
    }

    private val row = hasText("Tags") and hasClickAction()
    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun open() = page.onNode(row).performScrollTo().performSemanticsAction(SemanticsActions.OnClick) // The tabs float over it.
    private fun named(name: String) = page.onNode(hasContentDescription(name) and hasClickAction())
    private fun count(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().size

    @Test fun `the row says which it has, and opens to change them`() {
        show()
        page.onNode(row and hasText("beach")).assertExists()
        named("Your tag beach").assertExists()
        open()
        page.onNodeWithText("Your own labels for this book, like comfort read or borrowed from Mom. Only you see them.").assertExists()
        page.onNodeWithText("Tags you use").assertExists()
        page.everyTargetIsBigEnough()
        named("Add tag Mom's").performSemanticsAction(SemanticsActions.OnClick) // The tabs float over it.
        until { service.tags["c1"] == listOf("beach", "Mom's") }
        page.onNode(row and hasText("beach, Mom's")).assertExists()
        page.onNode(hasText("Tags you use")).assertDoesNotExist()
        named("Remove tag beach").performSemanticsAction(SemanticsActions.OnClick) // The tabs float over it.
        until { service.tags["c1"] == listOf("Mom's") && count(hasContentDescription("Your tag beach")) == 0 }
    }

    @Test fun `without one it says Add a tag, and a typed one joins the spelling you use`() {
        service.tags = mapOf("c2" to listOf("Beach"))
        show()
        page.onNode(row and hasText("Add a tag")).assertExists()
        open()
        val box = page.onNode(hasSetTextAction() and hasText("New tag"))
        box.performScrollTo().performTextInput("  beach ")
        page.onNodeWithText("Add tag").performScrollTo().performSemanticsAction(SemanticsActions.OnClick) // The tabs float over it.
        until { service.tags["c1"] == listOf("Beach") }
        box.performTextInput("beach")
        box.performImeAction()
        there(hasText("This book already has that tag."))
        box.performTextInput(" and sea")
        until { count(hasText("This book already has that tag.")) == 0 }
        box.performTextInput(", and more than it can take")
        there(hasText("A tag can be up to 24 characters."))
        page.onNodeWithText("Add tag").assertIsNotEnabled()
        box.performImeAction()
        page.waitForIdle()
        assertEquals(1, service.asked.count { it.startsWith("addTag") })
    }

    /** The row stands near the page's end, where the keyboard comes. */
    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun `what's typed stays over the keyboard, and all under it can be reached`() {
        show()
        page.onNode(row).performSemanticsAction(SemanticsActions.OnClick) // The tabs float over it.
        val box = page.onNode(hasSetTextAction() and hasText("New tag"))
        there(hasSetTextAction() and hasText("New tag"))
        box.performScrollTo().performSemanticsAction(SemanticsActions.OnClick)
        page.keyboard(300)
        page.waitForIdle()
        fun seen(what: SemanticsNodeInteraction) = what.getUnclippedBoundsInRoot().let { assertTrue("from ${it.top} to ${it.bottom}", it.top >= 0.dp && it.bottom <= 341.dp) }
        val line = box.getUnclippedBoundsInRoot().run { (top + bottom) / 2 }
        assertTrue("typed at $line", line in 0.dp..<341.dp)
        seen(box.performScrollTo())
        seen(page.onNodeWithText("Add tag").performScrollTo())
        seen(page.onNodeWithText("Reading log").performScrollTo())
    }

    @Test fun `ten are the most`() {
        service.tags = mapOf("c1" to (1..10).map { "tag $it" })
        show()
        open()
        page.onNodeWithText("That's 10 tags, the most a book can have. Take one off to add another.").assertExists()
        page.onNode(hasSetTextAction()).assertDoesNotExist()
        page.everyTargetIsBigEnough()
    }

    @Test fun `one that couldn't be saved goes away again, and it's said`() {
        service.before = { if ("Tag" in it) throw BackendError(null, "", "") }
        show()
        open()
        named("Add tag Mom's").performSemanticsAction(SemanticsActions.OnClick) // The tabs float over it.
        there(hasText("OK"))
        page.onNodeWithText("OK").performClick()
        page.onNode(row and hasText("beach")).assertExists()
        named("Add tag Mom's").assertExists()
    }

    @Test fun `a tap on one opens the Library on the books that carry it, at its top`() {
        show()
        page.runOnIdle { places.select(Tab.Library); places.turn(true); places.select(Tab.Home) }
        named("Your tag beach").performClick()
        there(hasText("beach: 2 of 3 books"))
        assertEquals(Tab.Library, places.tab)
        assertEquals(false, places.discovering)
        page.onNodeWithText("Clear").assertExists()
        page.runOnIdle { places.select(Tab.Home) }
        there(row)
        open()
        page.onNode(hasText("beach") and hasClickAction() and hasText("Tags").not()).performSemanticsAction(SemanticsActions.OnClick) // The tabs float over it.
        until { places.tab == Tab.Library }
    }

    @Test fun `until they're known there's no row`() {
        service.before = { if (it == "tags") throw BackendError(null, "", "") }
        places.open(BookKey("book-c1"))
        page.setContent { BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} } }
        there(hasText("Chapters"))
        page.onNode(row).assertDoesNotExist()
    }
}
