package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import io.github.jan.supabase.postgrest.from
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.discover.found
import live.bookworms.app.search.authors
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.Tab.Library
import live.bookworms.app.shell.Tab.Search
import live.bookworms.rules.FoundBook
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Putting books on your own shelves, from wherever a book has a menu. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class AddToShelfTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(row("Dune", "reading", 20.0), row("Emma", "want_to_read"), row("Circe", "want_to_read"))
        mine = listOf(MyShelf("s1", "Cozy", null, listOf("Emma")), MyShelf("s2", "Loaned", null, listOf("Dune", "Emma")))
        found = { q -> if (q == "saga") listOf(FoundBook("Saga Land", authors = listOf("Richard Fidler"), openLibraryId = "OL2W"), FoundBook("Emma", authors = listOf("Ana Writer"), bookId = "book-Emma")) else emptyList() }
    }
    private val copies = copiesHere()
    private val places = Places()

    private fun start(tab: Tab = Tab.Library, show: (@Composable () -> Unit) -> Unit = page::setContent) {
        places.select(tab)
        val account = Account(ME, "sam@example.com")
        show { BookWormsTheme { MainScreen(service, copies, account, places) {} } }
        if (tab == Tab.Library) there(hasText("3 books"))
        page.waitUntil(5_000) { page.waitForIdle(); "shelves" in service.asked }
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun on(shelf: String, vararg books: String) = page.waitUntil(5_000) { page.waitForIdle(); service.mine.find { it.name == shelf }?.books == books.toList() }
    private fun named(name: String) = page.onNode(hasClickAction() and (hasContentDescription(name) or hasText(name)))
    private fun choice(what: String) = hasText(what) and hasClickAction() and hasAnyAncestor(isPopup())
    private fun choose(what: String) {
        there(choice(what))
        page.onNode(choice(what)).performScrollTo().performClick()
    }
    private fun hold(title: String) {
        val book = hasContentDescription(title, substring = true) and hasClickAction() and hasAnyAncestor(isPopup()).not()
        there(book)
        page.onNode(book).performTouchInput { longClick() }
        there(choice("Add to shelf…"))
    }
    private val field = hasSetTextAction()
    private fun name(shelf: String) {
        there(field and hasText("Name"))
        page.onNode(field and hasText("Name")).performTextInput(shelf)
        named("Save").performClick()
        gone(field and hasText("Name"))
    }

    @Test fun `a book goes on and off a shelf from its menu`() {
        start()
        hold("Emma by")
        page.onNode(choice("Add to shelf…") and hasText("On 2 shelves")).assertExists()
        choose("Add to shelf…")
        there(choice("New shelf…"))
        page.onNode(choice("Remove from library")).assertDoesNotExist()
        page.onNode(choice("Cozy")).assertIsOn()
        page.everyTargetIsBigEnough()
        choose("Cozy")
        there(hasText("Taken off Cozy"))
        on("Cozy")
        named("Undo").performClick()
        on("Cozy", "Emma")

        hold("Circe by")
        page.onNode(hasText("On ", substring = true) and hasAnyAncestor(isPopup())).assertDoesNotExist()
        choose("Add to shelf…")
        page.onNode(choice("Cozy")).assertIsOff()
        choose("Cozy")
        there(hasText("Added to Cozy"))
        on("Cozy", "Circe", "Emma")
    }

    @Test fun `from its shelves the menu goes back to the rest`() {
        start()
        hold("Dune by")
        choose("Add to shelf…")
        there(choice("New shelf…"))
        choose("Add to shelf")
        there(choice("Remove from library"))
        page.onNode(choice("New shelf…")).assertDoesNotExist()
    }

    @Test fun `a new shelf starts with the book it was made for`() {
        start()
        hold("Dune by")
        choose("Add to shelf…")
        choose("New shelf…")
        name("Desert")
        on("Desert", "Dune")
        there(hasText("Added to Desert"))
    }

    private fun pick(vararg titles: String) {
        there(hasContentDescription("Filter and view"))
        named("Filter and view").performClick()
        page.onNode(hasText("Select books") and hasClickAction()).performScrollTo().performClick()
        there(hasText("None selected"))
        for (title in titles) page.onNode(isToggleable() and hasContentDescription(title, substring = true)).performSemanticsAction(SemanticsActions.OnClick)
        there(hasText("${titles.size} selected"))
    }

    @Test fun `several at once, and then the picking is over`() {
        start()
        pick("Dune", "Emma", "Circe")
        page.everyTargetIsBigEnough()
        named("Add to shelf…").performClick()
        choose("Cozy")
        there(hasText("Added 2 books to Cozy"))
        gone(isToggleable())
        assertEquals(setOf("Dune", "Emma", "Circe"), service.mine.first { it.name == "Cozy" }.books.toSet())
        named("Undo").performClick()
        on("Cozy", "Emma")
    }

    @Test fun `several on a shelf made for them`() {
        start()
        pick("Dune", "Circe")
        named("Add to shelf…").performClick()
        choose("New shelf…")
        name("Two")
        there(hasText("Added 2 books to Two"))
        gone(isToggleable())
        assertEquals(setOf("Dune", "Circe"), service.mine.first { it.name == "Two" }.books.toSet())
    }

    /** A new shelf for two books, which the database takes its time to put there. */
    private fun making(): CompletableDeferred<Unit> {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("putOnShelf")) answer.await() }
        pick("Dune", "Circe")
        named("Add to shelf…").performClick()
        choose("New shelf…")
        there(field and hasText("Name"))
        page.onNode(field and hasText("Name")).performTextInput("Two")
        named("Save").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); service.asked.any { it.startsWith("putOnShelf") } }
        return answer
    }

    private fun closed() {
        named("Cancel").performClick()
        there(hasText("Discard"))
        named("Discard").performClick()
        gone(field)
    }

    @Test fun `the picking ends too when the phone turned while it was saved`() {
        val again = StateRestorationTester(page)
        start(show = again::setContent)
        val answer = making()
        again.emulateSavedInstanceStateRestore()
        there(field)
        answer.complete(Unit)
        gone(field)
        there(hasText("Added 2 books to Two"))
        gone(isToggleable())
    }

    @Test fun `closed while it was saved, the picking ends once it is`() {
        start()
        val answer = making()
        closed()
        page.onNodeWithText("2 selected").assertExists()
        answer.complete(Unit)
        there(hasText("Added 2 books to Two"))
        gone(isToggleable())
    }

    @Test fun `what you picked since stays picked`() {
        start()
        val answer = making()
        closed()
        page.onNode(isToggleable() and hasContentDescription("Emma", substring = true)).performSemanticsAction(SemanticsActions.OnClick)
        there(hasText("3 selected"))
        answer.complete(Unit)
        there(hasText("Added 2 books to Two"))
        named("Add to shelf…").performClick()
        choose("New shelf…")
        there(field and hasText("Name"))
        named("Cancel").performClick()
        gone(field)
        page.onNodeWithText("3 selected").assertExists()
    }

    @Test fun `without naming one the books stay picked`() {
        start()
        pick("Dune", "Circe")
        named("Add to shelf…").performClick()
        choose("New shelf…")
        there(field and hasText("Name"))
        named("Cancel").performClick()
        gone(field)
        page.onNodeWithText("2 selected").assertExists()
    }

    private fun search() {
        start(Tab.Search)
        there(field)
        page.onNode(field).performTextInput("saga")
        there(hasText("Saga Land"))
        page.onNode(hasText("Saga Land") and hasClickAction()).performTouchInput { longClick() }
    }

    @Test fun `a found book goes straight on a shelf, and on Want to read`() {
        search()
        choose("Add to a shelf…")
        choose("Cozy")
        there(hasText("Added to Cozy"))
        val copy = service.books.single { it.book.title == "Saga Land" }
        assertEquals("want_to_read", copy.status)
        on("Cozy", copy.id, "Emma")
        there(hasText("Added to Want to read"))
    }

    @Test fun `without shelves a found book has no way to one`() {
        service.mine = emptyList()
        search()
        there(choice("Share"))
        page.onNode(choice("Add to a shelf…")).assertDoesNotExist()
    }

    private val shelves = hasText("Shelves") and hasClickAction()
    private fun open(bookId: String) {
        places.open(BookKey(bookId))
        page.setContent { BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), places) {} } }
        there(shelves)
    }

    @Test fun `its page names its shelves, and opens to change them`() {
        open("book-Emma")
        page.onNode(shelves and hasText("Cozy, Loaned")).performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasText("Cozy") and hasStateDescription("On")).assertExists()
        page.onNode(hasText("Cozy") and hasStateDescription("On")).performSemanticsAction(SemanticsActions.OnClick) // The tabs float over both.
        on("Cozy")
        there(shelves and hasText("Loaned"))
        page.onNode(hasText("Cozy") and hasStateDescription("Off")).performSemanticsAction(SemanticsActions.OnClick)
        on("Cozy", "Emma")
        page.everyTargetIsBigEnough()
        named("New shelf").performSemanticsAction(SemanticsActions.OnClick)
        name("Austen")
        on("Austen", "Emma")
        there(shelves and hasText("Cozy, Loaned, Austen"))
    }

    @Test fun `on none it says what shelves are for`() {
        service.mine = emptyList()
        open("book-Circe")
        page.onNode(shelves and hasText("Add to a shelf")).performSemanticsAction(SemanticsActions.OnClick)
        page.onNodeWithText("Group books your way, like Favorites or Cozy fantasy. Friends see them on your profile.").assertExists()
    }
}
