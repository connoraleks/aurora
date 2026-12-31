package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.unit.dp
import androidx.test.espresso.Espresso
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.search.yours
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.BookKey
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.SeriesStackKey
import live.bookworms.app.shell.StackKey
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.Tab.Library
import live.bookworms.rules.MissingBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Stacks in the Library: on the shelves, on a page of their own, and in the menus. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class StacksScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private fun dune(number: Int, year: Int?, stack: String? = "t1") = row("Dune $number", "finished", 100.0, finished = year?.let { "$it-05-01" }, id = "d$number").run {
        copy(stackId = stack, book = book.copy(seriesName = "Dune", seriesPosition = number.toDouble(), series = JsonPrimitive("dune")))
    }

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply {
        books = listOf(dune(1, 2024), dune(2, 2025), dune(3, 2026), row("Emma", "finished", 100.0, finished = "2026-02-01"), row("Circe", "want_to_read"), row("Hild", "want_to_read"))
        stacks = mapOf("t1" to "Sand")
    }
    private val copies = copiesHere()
    private val places = Places().apply { select(Tab.Library) }

    @Composable
    private fun App(on: Places = places) = BookWormsTheme { MainScreen(service, copies, Account(ME, "sam@example.com"), on) {} }

    private fun start() {
        page.setContent { App() }
        there(book("Emma"))
    }

    private fun there(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty() }
    private fun gone(what: SemanticsMatcher) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(what).fetchSemanticsNodes().isEmpty() }
    private fun until(what: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); what() }
    private fun named(name: String) = hasClickAction() and (hasContentDescription(name) or hasText(name))
    private fun book(title: String) = hasContentDescription(title, substring = true) and hasClickAction()
    private fun choice(what: String) = hasText(what) and hasClickAction() and hasAnyAncestor(isPopup())

    private fun tap(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnClick)
    }
    private fun choose(what: String) = tap(choice(what))
    private fun hold(what: SemanticsMatcher) {
        there(what)
        page.onNode(what).performSemanticsAction(SemanticsActions.OnLongClick)
    }
    private fun scrollTo(what: SemanticsMatcher) = page.onNode(hasScrollToNodeAction()).performScrollToNode(what)
    private fun back() = page.runOnUiThread { Espresso.pressBackUnconditionally() }
    private fun options(pick: () -> Unit) {
        tap(hasContentDescription("Filter and view"))
        there(hasText("Show as"))
        pick()
        tap(named("Close"))
        gone(hasText("Show as"))
    }
    private fun picking() {
        tap(hasContentDescription("Filter and view"))
        tap(hasText("Select books"))
        there(hasText("None selected"))
    }
    private fun note(words: String) = there(hasText(words))

    private val sand = hasContentDescription("Stack Sand, 3 books, read 2024–26") and hasClickAction()
    private val series = hasContentDescription("Stack Dune, 3 books, read 2024–26") and hasClickAction()

    // On the shelves

    @Test fun `a stack stands among the books, and the shelf counts what's in it`() {
        start()
        there(sand)
        page.onNode(book("Dune 1")).assertDoesNotExist()
        page.onNode(isHeading() and hasText("4 books")).assertExists()
        page.onNodeWithText("Sand", useUnmergedTree = true).assertIsDisplayed()
        page.onNodeWithText("3 books · 2024–26", useUnmergedTree = true).assertIsDisplayed()
        page.everyTargetIsBigEnough()
    }

    @Test fun `in the list it's one line`() {
        start()
        options { tap(named("List")) }
        there(hasText("Sand") and hasText("Stack of 3 books, read 2024–26") and hasClickAction())
        page.onNode(hasText("Dune 1") and hasClickAction()).assertDoesNotExist()
        page.everyTargetIsBigEnough()
    }

    @Test fun `picking a stack picks its books, and it shows when only some are`() {
        start()
        there(sand)
        picking()
        page.onNode(sand).assertIsOff()
        tap(sand)
        there(hasText("3 selected"))
        page.onNode(sand).assertIsOn()
        // One of them alone, found by a search, leaves the picking.
        tap(named("Search your library"))
        there(hasSetTextAction())
        page.onNode(hasSetTextAction()).performTextInput("dune 2")
        tap(book("Dune 2"))
        there(hasText("None selected"))
        tap(named("Close search"))
        there(hasText("2 selected"))
        page.onNode(sand).assert(SemanticsMatcher.expectValue(SemanticsProperties.ToggleableState, ToggleableState.Indeterminate))
        tap(sand)
        there(hasText("3 selected"))
        tap(sand)
        there(hasText("None selected"))
        tap(named("Select all"))
        there(hasText("6 selected"))
        page.onNode(sand).assertIsOn()
    }

    @Test fun `each year says where its books went, and leads there`() {
        start()
        options { tap(named("Year read")) }
        val line = hasText("1 book in your “Sand” stack, under Read in 2026") and hasClickAction()
        there(isHeading() and hasText("Read in 2026"))
        scrollTo(hasText("Read in 2024"))
        until { page.onAllNodes(line).fetchSemanticsNodes().size == 2 }
        page.onAllNodes(line)[0].performSemanticsAction(SemanticsActions.OnClick)
        there(isHeading() and hasText("Read 2024–26"))
        assertEquals(StackKey("t1"), places.stack(Tab.Library).last())
    }

    @Test fun `with Stack series each series is one stack, and yours that is one gives way`() {
        start()
        there(sand)
        options { tap(isToggleable() and hasText("Stack series")) }
        there(series)
        page.onNode(sand).assertDoesNotExist()
        // One of your shelves has its own order, and no stacks.
        tap(series)
        there(hasText("Every book of this series in your library, in reading order. Books you add later join the stack by themselves."))
        assertEquals(SeriesStackKey("dune"), places.stack(Tab.Library).last())
    }

    // Its page

    private fun opened() {
        start()
        tap(sand)
        there(isHeading() and hasText("Read 2024–26"))
    }

    @Test fun `it opens on its books in order, with what was read when`() {
        opened()
        page.onNode(isHeading() and hasText("Sand")).assertExists()
        page.onNodeWithText("You read these over 2024–26. The stack sits with the year of your latest finish, and every book still counts in the year you read it.").assertIsDisplayed()
        for ((number, year) in listOf(1 to 2024, 2 to 2025, 3 to 2026)) {
            page.onNodeWithText("#$number · $year", useUnmergedTree = true).assertExists()
            page.onNode(hasContentDescription("Dune $number by Ana Writer, book $number, read in $year") and hasClickAction()).assertExists()
        }
        page.everyTargetIsBigEnough()
        tap(book("Dune 2"))
        until { places.stack(Tab.Library).last() == BookKey("book-d2") }
    }

    @Test fun `its shelf says when they were read, or where they stand`() {
        assertEquals("Read in 2026", stackShelf(listOf(dune(1, 2026), dune(2, 2026)))!!.title)
        assertEquals("Read, date unknown", stackShelf(listOf(dune(1, null), dune(2, null)))!!.title)
        assertEquals("Want to read", stackShelf(listOf(row("Circe", "want_to_read"), row("Hild", "want_to_read")))!!.title)
        assertNull(stackShelf(emptyList()))
        // Numbers only where they share a series, years only over more than one.
        val mixed = stackShelf(listOf(dune(1, 2026), row("Emma", "finished", 100.0, finished = "2026-02-01")))!!
        assertEquals(listOf(null, null), mixed.books.map { it.place ?: it.year })
    }

    @Test fun `it's renamed, and without a name goes back to its series'`() {
        opened()
        tap(named("Stack options"))
        choose("Rename…")
        there(hasText("Leave it empty to name the stack after its series or author."))
        page.onNode(hasSetTextAction()).performTextReplacement("Spice")
        tap(named("Save"))
        there(isHeading() and hasText("Spice"))
        until { service.stacks["t1"] == "Spice" }
        tap(named("Stack options"))
        choose("Rename…")
        there(hasSetTextAction() and hasText("Spice"))
        page.onNode(hasSetTextAction()).performTextReplacement(" ")
        tap(named("Save"))
        there(isHeading() and hasText("Dune"))
        until { "renameStack t1 Dune by itself" in service.asked }
    }

    @Test fun `a name that's too long is told, not cut`() {
        opened()
        tap(named("Stack options"))
        choose("Rename…")
        there(hasSetTextAction())
        page.onNode(hasSetTextAction()).performTextReplacement("x".repeat(61))
        tap(named("Save"))
        there(hasText("That's 61 characters. A name can have 60."))
        assertTrue(service.asked.none { it.startsWith("renameStack") })
    }

    @Test fun `taking it apart is asked first, and leads back to the Library`() {
        opened()
        tap(named("Stack options"))
        choose("Unstack all")
        there(hasText("Unstack “Sand”?"))
        page.onNodeWithText("Every book stays in your library.").assertIsDisplayed()
        tap(named("Cancel"))
        gone(hasText("Unstack “Sand”?"))
        tap(named("Stack options"))
        choose("Unstack all")
        tap(hasText("Unstack all") and hasClickAction())
        there(book("Emma"))
        note("Unstacked 3 books")
        there(book("Dune 1"))
        assertEquals(1, places.stack(Tab.Library).size)
    }

    @Test fun `one that's gone on another device closes with a word`() {
        opened()
        service.books = service.books.map { it.copy(stackId = null) }
        service.stacks = emptyMap()
        tap(named("Stack options"))
        choose("Rename…")
        page.onNode(hasSetTextAction()).performTextReplacement("Spice")
        tap(named("Save"))
        there(book("Emma"))
        note("That stack isn't there anymore.")
        assertEquals(1, places.stack(Tab.Library).size)
    }

    @Test fun `one taken apart elsewhere closes with a word, however long ago you changed it here`() {
        opened()
        hold(book("Dune 1"))
        choose("Take out of “Sand”")
        note("Taken out of the stack")
        until { "unstack d1" in service.asked }
        page.mainClock.advanceTimeBy(10_000)
        gone(hasText("Taken out of the stack"))
        service.books = service.books.map { it.copy(stackId = null) }
        service.stacks = emptyMap()
        page.onNode(hasScrollToNodeAction()).performTouchInput { swipeDown() }
        there(book("Emma"))
        note("That stack isn't there anymore.")
    }

    @Test fun `the book's page takes it out too, and one that came apart by that closes without a word`() {
        service.books = service.books.map { if (it.id == "d3") it.copy(stackId = null) else it }
        start()
        tap(hasContentDescription("Stack Sand", substring = true) and hasClickAction())
        there(isHeading() and hasText("Read 2024–25"))
        tap(book("Dune 1"))
        tap(hasContentDescription("More"))
        choose("Take out of “Sand”")
        note("Taken out of the stack")
        until { service.stacks.isEmpty() }
        page.mainClock.advanceTimeBy(10_000)
        gone(hasText("Taken out of the stack"))
        back()
        there(book("Emma"))
        until { places.stack(Tab.Library).size == 1 }
        page.onNodeWithText("That stack isn't there anymore.").assertDoesNotExist()
    }

    @Test fun `it comes back after Android closed the app`() {
        places.open(StackKey("t1"))
        val kept = Places.of(places.save())
        assertEquals(StackKey("t1"), kept.stack(Tab.Library).last())
        page.setContent { App(kept) }
        there(isHeading() and hasText("Read 2024–26"))
    }

    @Test fun `a page of one that went meanwhile closes`() {
        service.books = service.books.map { it.copy(stackId = null) }
        service.stacks = emptyMap()
        places.open(StackKey("t1"))
        start()
        note("That stack isn't there anymore.")
        assertEquals(1, places.stack(Tab.Library).size)
    }

    @Test fun `a stack waits for how your Library shows its books`() {
        val shelf = ShelfModel(service, copies, ME) { 0 }
        val notes = Notes()
        val adding = Adding(service, shelf, BookActions(service, shelf, notes))
        val missing = SeriesStackModel(service, shelf, "dune")
        var layout by mutableStateOf<Layout?>(null)
        page.setContent {
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { SeriesStackPage("dune", null, missing, shelf, notes, layout, null, emptyMap(), adding, {}, { fail("It closed") }) {} } }
        }
        there(isHeading() and hasText("Dune"))
        page.onNode(book("Dune 1")).assertDoesNotExist()
        page.runOnIdle { layout = Layout.Spines }
        there(book("Dune 1"))
    }

    @Test fun `a series' stack has what's missing too`() {
        service.inSeries = mapOf("dune" to ("dune" to listOf(MissingBook("m4", "Dune 4", null, 4.0))))
        start()
        page.runOnUiThread { places.open(SeriesStackKey("dune")) }
        there(isHeading() and hasText("Dune"))
        there(hasContentDescription("Dune 4, book 4, not in your library"))
        page.onNode(book("Dune 1")).assertExists()
        page.onNode(named("Stack options")).assertDoesNotExist()
    }

    @Test fun `it closes with its last book`() {
        service.books = service.books.filter { it.stackId == null || it.id == "d1" }.map { it.copy(stackId = null) }
        start()
        page.runOnUiThread { places.open(SeriesStackKey("dune")) }
        there(isHeading() and hasText("Dune"))
        hold(book("Dune 1"))
        choose("Remove from library")
        tap(hasText("Remove") and hasClickAction())
        there(book("Emma"))
        note("Removed Dune 1")
        assertEquals(1, places.stack(Tab.Library).size)
    }

    // From the menus

    @Test fun `a book in a stack can be taken out of it, and put back`() {
        opened()
        hold(book("Dune 1"))
        choose("Take out of “Sand”")
        note("Taken out of the stack")
        gone(book("Dune 1"))
        until { "unstack d1" in service.asked }
        tap(named("Undo"))
        there(book("Dune 1"))
    }

    @Test fun `taking one of two out closes the page, and its note keeps Undo`() {
        service.books = service.books.map { if (it.id == "d3") it.copy(stackId = null) else it }
        start()
        tap(hasContentDescription("Stack Sand", substring = true) and hasClickAction())
        there(isHeading() and hasText("Read 2024–25"))
        hold(book("Dune 1"))
        choose("Take out of “Sand”")
        there(book("Emma"))
        note("Taken out of the stack")
        tap(named("Undo"))
        there(hasContentDescription("Stack Sand", substring = true) and hasClickAction())
    }

    @Test fun `a book in no stack isn't offered to leave one`() {
        start()
        hold(book("Emma"))
        there(choice("Share"))
        page.onNode(hasText("Take out of", substring = true)).assertDoesNotExist()
    }

    @Test fun `held, a stack of yours offers a new name and taking it apart`() {
        start()
        hold(sand)
        choose("Rename…")
        there(hasSetTextAction() and hasText("Sand"))
        tap(named("Cancel"))
        gone(hasSetTextAction())
        options { tap(named("List")) }
        tap(hasContentDescription("Options for the stack Sand"))
        choose("Unstack all")
        there(hasText("Unstack “Sand”?"))
    }

    @Test fun `a series' stack has no menu`() {
        start()
        options { tap(isToggleable() and hasText("Stack series")) }
        there(series)
        page.onNode(series).assert(SemanticsMatcher.keyNotDefined(SemanticsActions.OnLongClick))
        options { tap(named("List")) }
        there(hasText("Stack of 3 books, read 2024–26") and hasClickAction())
        page.onNode(hasContentDescription("Options for the stack", substring = true)).assertDoesNotExist()
    }

    private fun more() = tap(named("More for these books"))

    @Test fun `picked books become a stack`() {
        start()
        picking()
        tap(book("Circe"))
        there(hasText("1 selected"))
        more()
        there(choice("Not set"))
        page.onNode(choice("Stack")).assertIsNotEnabled()
        page.onNode(hasText("Pick two or more books first")).assertExists()
        page.runOnUiThread { Espresso.pressBackUnconditionally() }
        gone(choice("Not set"))
        tap(book("Hild"))
        there(hasText("2 selected"))
        more()
        choose("Stack")
        note("Stacked 2 books")
        gone(hasText("2 selected"))
        there(hasContentDescription("Stack Ana Writer, 2 books") and hasClickAction())
        tap(named("Undo"))
        there(book("Circe"))
    }

    @Test fun `books that can't be one stack stay picked, and it says why`() {
        start()
        picking()
        tap(book("Circe"))
        tap(book("Emma"))
        there(hasText("2 selected"))
        more()
        choose("Stack")
        note("Stacks hold books with one status, like all Read.")
        page.onNodeWithText("2 selected").assertExists()
        assertTrue(service.asked.none { it.startsWith("stackBooks") })
    }

    @Test fun `when it isn't saved the picking stays too`() {
        service.before = { if (it.startsWith("stackBooks")) throw BackendError(500, "", "") }
        start()
        picking()
        tap(book("Circe"))
        tap(book("Hild"))
        there(hasText("2 selected"))
        more()
        choose("Stack")
        there(hasText("That didn't save."))
        page.onNodeWithText("2 selected").assertExists()
    }
}
