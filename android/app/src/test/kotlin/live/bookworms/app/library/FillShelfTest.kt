package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.map
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.discover.found
import live.bookworms.app.search.authors
import live.bookworms.app.search.yours
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.Search
import live.bookworms.app.usage.Counted
import live.bookworms.app.usage.LocalCounts
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** "Add books" on a shelf of your own. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class FillShelfTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Dune", "reading", 20.0), row("Emma", "want_to_read"), row("Circe", "want_to_read"))
        mine = listOf(MyShelf("s1", "Cozy", null, listOf("Emma")), MyShelf("s2", "Everything", null, listOf("Dune", "Emma", "Circe")))
        found = { q ->
            when (q) {
                "saga" -> listOf(FoundBook("Saga Land", authors = listOf("Richard Fidler"), publishedYear = 2017, googleBooksId = "g1")) + (1..14).map { FoundBook("Saga $it", openLibraryId = "OL${it}W") }
                "emma" -> listOf(FoundBook("Emma", authors = listOf("Ana Writer"), bookId = "book-Emma", shelf = "want_to_read"), FoundBook("Emma in Paris", openLibraryId = "OL99W"))
                else -> emptyList()
            }
        }
    }
    private val copies = copiesHere()
    private val places = Places().apply { select(Tab.Library) }
    private val turns by lazy { StateRestorationTester(page) }
    private val account = Account(ME, "sam@example.com")

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun named(name: String) = hasClickAction() and (hasContentDescription(name) or hasText(name))
    private fun tap(name: String) {
        there(named(name))
        page.onNode(named(name)).performScrollTo().performClick()
    }
    private fun on(vararg books: String) = page.waitUntil(5_000) { page.waitForIdle(); service.mine.first { it.id == "s1" }.books == books.toList() }
    private val field = hasSetTextAction()
    private val counted = Counted()

    private fun open(shelf: String = "Cozy (1)") {
        turns.setContent { CompositionLocalProvider(LocalCounts provides counted) { BookWormsTheme { MainScreen(service, copies, account, places) {} } } }
        there(hasText("3 books"))
        page.onNode(hasContentDescription("Shelf")).performClick()
        val choice = hasText(shelf) and hasClickAction() and hasAnyAncestor(isPopup())
        there(choice)
        page.onNode(choice).performClick()
        val add = hasContentDescription("Add books") and hasClickAction()
        there(add)
        page.onNode(add).performClick()
        there(isHeading() and hasText("Add to ${shelf.substringBefore(" (")}"))
    }

    private fun type(words: String) {
        page.onNode(field).performTextReplacement(words)
        page.waitForIdle()
    }

    @Test fun `a book of yours goes on with a tap, and off again`() {
        open()
        page.onNode(isHeading() and hasText("In your library")).assertExists()
        there(named("Add Dune"))
        page.onNode(named("Add Emma")).assertDoesNotExist()
        page.everyTargetIsBigEnough()
        tap("Add Dune")
        on("Dune", "Emma")
        tap("Added. Take Dune off this shelf")
        on("Emma")
        there(named("Add Dune"))
        tap("Add Circe")
        on("Circe", "Emma")
        page.onNode(hasContentDescription("Close") and hasClickAction()).performClick()
        gone(field)
        there(hasContentDescription("Shelf") and hasStateDescription("Cozy, 2 books"))
    }

    @Test fun `on and straight off again ends as you tapped it`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("putOnShelf")) gate.await() }
        open()
        tap("Add Dune")
        tap("Added. Take Dune off this shelf")
        there(named("Add Dune"))
        gate.complete(Unit)
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.any { it.startsWith("takeOffShelf") } }
        on("Emma")
        page.onNode(named("Add Dune")).assertExists()
    }

    @Test fun `a search finds yours, on it or not, and new ones after them`() {
        open()
        type("emma")
        there(named("Added. Take Emma off this shelf"))
        there(named("Add Emma in Paris"))
        page.onAllNodes(hasText("Emma")).assertCountEquals(1)
        type("saga")
        there(isHeading() and hasText("More books"))
        there(named("Add Saga Land"))
        page.onNode(isHeading() and hasText("In your library")).assertDoesNotExist()
        page.onNode(named("Add Saga 11")).assertExists()
        page.onNode(named("Add Saga 12")).assertDoesNotExist()
        page.onNodeWithText("Some results powered by Google.").assertExists()
    }

    @Test fun `a new book comes in on Want to read too, and stays there when it's taken off`() {
        open()
        type("saga")
        tap("Add Saga Land")
        there(named("Added. Take Saga Land off this shelf"))
        page.onNodeWithText("On Want to read too").assertExists()
        val copy = service.books.single { it.book.title == "Saga Land" }
        assertEquals("want_to_read", copy.status)
        on(copy.id, "Emma")
        tap("Added. Take Saga Land off this shelf")
        on("Emma")
        there(named("Add Saga Land"))
        tap("Add Saga Land")
        on(copy.id, "Emma")
        assertEquals("It came in once", 1, service.asked.count { it.startsWith("shelve ") })
    }

    @Test fun `each time there's nothing to pick it says why`() {
        open("Everything (3)")
        there(hasText("Every book in your library is on this shelf. Search for a new one."))
        type("zzz")
        there(hasText("No books match. Try fewer words."))
        assertEquals(Screen.FindABook, counted.screen)
        page.mainClock.advanceTimeBy(2_500)
        there(hasText("No books match. Try fewer words."))
        assertEquals(listOf("Search.noResults · book"), counted.signals)
        service.before = { if (it.startsWith("searchBooks")) throw BackendError(503, "", "") }
        type("yyy")
        there(hasText("Book search isn't responding. Try again in a moment."))
    }

    @Test fun `what isn't saved is said, and the row shows what the shelf holds`() {
        service.before = { if (it.startsWith("putOnShelf")) throw BackendError(500, "", "") }
        open()
        tap("Add Dune")
        there(hasText("That didn't save."))
        page.onNode(named("OK")).performClick()
        there(named("Add Dune"))
        on("Emma")
        // The new book itself did come in.
        type("saga")
        tap("Add Saga Land")
        there(hasText("That didn't save."))
        page.onNode(named("OK")).performClick()
        there(named("Add Saga Land"))
        assertEquals(1, service.books.count { it.book.title == "Saga Land" })
    }

    @Test fun `your words and what came in stay when the phone turns`() {
        open()
        type("saga")
        tap("Add Saga Land")
        there(hasText("On Want to read too"))
        turns.emulateSavedInstanceStateRestore()
        there(hasText("On Want to read too"))
        page.onNode(field and hasText("saga")).assertExists()
        page.onNode(named("Added. Take Saga Land off this shelf")).assertExists()
    }

    @Test fun `Search doesn't remember what was looked for here`() {
        open()
        type("saga")
        there(named("Add Saga Land"))
        page.onNode(hasContentDescription("Close") and hasClickAction()).performClick()
        gone(field)
        page.runOnUiThread { places.select(Tab.Search) }
        there(hasText("Add another way"))
        page.onNodeWithText("Recent").assertDoesNotExist()
        page.onNodeWithText("saga").assertDoesNotExist()
    }

    @Test fun `it goes with its shelf`() {
        open()
        service.mine = service.mine.drop(1)
        tap("Add Dune")
        gone(field)
        there(hasText("That shelf isn't there anymore."))
        there(hasContentDescription("Shelf") and hasStateDescription("All books, 3 books"))
    }

    @Test fun `the shelf ends with a way to it too, but not while you're looking for something`() {
        open()
        page.onNode(hasContentDescription("Close") and hasClickAction()).performClick()
        gone(field)
        page.onNode(hasText("Add books") and hasClickAction()).performScrollTo().performClick()
        there(isHeading() and hasText("Add to Cozy"))
        page.onNode(hasContentDescription("Close") and hasClickAction()).performClick()
        gone(field)
        page.onNode(named("Search your library")).performClick()
        there(field)
        page.onNode(field).performTextInput("em")
        there(hasText("“em”: 1 of 1 book"))
        page.onNode(hasText("Add books")).assertDoesNotExist()
    }
}
