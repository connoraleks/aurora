package live.bookworms.app.library

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHasNoClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.unit.DpRect
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.shell.LongPage
import live.bookworms.rules.BookKind
import live.bookworms.rules.GroupBy
import live.bookworms.rules.InsideOrder
import live.bookworms.rules.LibraryArrangement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class LibraryScreenTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend()
    private val copies = copiesHere()
    private val opened = mutableListOf<String>()
    private val toTop = mutableIntStateOf(0)

    private var discovering by mutableStateOf(false)
    private val finds = mutableListOf<String>()
    private lateinit var library: LibraryModel
    private var imports = 0
    private var checks by mutableIntStateOf(0)

    private fun show() {
        val model = ShelfModel(service, copies, ME)
        val tags = TagStore(service, copies, ME)
        val notes = Notes()
        val mine = MyShelves(service, model.books, { model.refresh() }, copies, ME, notes)
        val looks = ShelfLooks(service, copies, ME, notes)
        library = LibraryModel(service, model, tags, mine.all, MutableStateFlow(null), copies, ME)
        page.setContent {
            LaunchedEffect(Unit) { tags.load() }
            BookWormsTheme { CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { LibraryScreen(model, library, mine, looks, Adding(service, model, BookActions(service, model, notes)), discovering, { discovering = it }, finds::add, { imports++ }, checks, toTop.intValue, { _, _, _ -> }, { list, head -> LongPage(null, list = list) { item("head") { head() }; item("rows") { Text("Books for you") } } }, { _, _ -> }, open = opened::add) } }
        }
    }

    private fun appears(words: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty() }
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))
    private fun cover(says: String) = page.onNodeWithContentDescription(says)
    private fun place(says: String): DpRect = cover(says).getUnclippedBoundsInRoot()
    private fun scrollTo(what: String) = page.onNode(hasScrollToNodeAction()).performScrollToNode(hasContentDescription(what) or hasText(what))

    private fun fails(status: Int?) {
        service.before = { throw BackendError(status, "", "") }
    }

    @Test fun `a shelf for each status, with how many stand on it`() {
        service.books = listOf(
            row("Piranesi", percent = 41.8, author = "Susanna Clarke"), row("Circe", "finished", 100.0, rating = 9), row("Emma", "finished", 100.0),
            row("Dune", "want_to_read"), row("Ulysses", "did_not_finish", 12.0),
        )
        show()
        appears("5 books")
        heading("Library").assertIsDisplayed()
        for ((shelf, count) in listOf("Reading now" to "1 book", "Read" to "2 books", "Want to read" to "1 book", "Didn't finish" to "1 book")) {
            scrollTo(shelf)
            page.onNode(isHeading() and hasText(shelf) and hasText(count)).assertIsDisplayed()
        }
    }

    @Test fun `with nothing read it only says how many`() {
        service.books = listOf(row("Dune", "want_to_read"))
        show()
        appears("1 book")
    }

    @Test fun `TalkBack hears the book, and how far you are or your stars, and a tap opens it`() {
        service.books = listOf(
            row("Piranesi", percent = 41.8, author = "Susanna Clarke"), row("Circe", "finished", 100.0, "Madeline Miller", rating = 9),
            row("Emma", "finished", 100.0, "Jane Austen"), row("Beowulf", "want_to_read", author = null),
        )
        show()
        appears("4 books")
        for (says in listOf("Piranesi by Susanna Clarke, 41%", "Circe by Madeline Miller, 4.5 stars", "Emma by Jane Austen", "Beowulf")) {
            scrollTo(says)
            cover(says).assertIsDisplayed().assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Button)).performClick()
        }
        assertEquals(listOf("Piranesi", "Circe", "Emma", "Beowulf").map { "book-$it" }, opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `odd books keep the grid in line`() {
        val endless = "A very long title that never seems to end ".repeat(8).take(300)
        service.books = listOf(row(endless, updated = "2026-12-03"), row("No author", author = null, updated = "2026-12-02"), row("Plain", percent = 50.0, updated = "2026-12-01"), row("Next row", updated = "2026-11-01"))
        show()
        appears("4 books")
        val (long, bare, plain, next) = listOf("$endless by Ana Writer, 0%", "No author, 0%", "Plain by Ana Writer, 50%", "Next row by Ana Writer, 0%").map(::place)
        assertEquals(listOf(long.top, long.top), listOf(bare.top, plain.top))
        assertEquals(long.width.value, plain.width.value, 1f)
        assertEquals(long.height.value, plain.height.value, 1f)
        assertTrue(next.top >= long.bottom && next.left == long.left)
        assertTrue(plain.right <= 391.5.dp)
    }

    @Test fun `three to a row on a phone`() = columns(3)

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `four from 600 wide`() = columns(4)

    @Test @Config(qualifiers = "w1280dp-h800dp-land-xhdpi")
    fun `more on a tablet, so a cover stays a cover's size`() = columns(8)

    private fun columns(expected: Int) {
        service.books = List(12) { row("Book $it", "want_to_read", author = null, updated = "2026-12-${28 - it}") }
        show()
        appears("12 books")
        val top = place("Book 0").top
        assertEquals(expected, (0 until 12).count { place("Book $it").top == top })
    }

    @Test fun `without a connection your books stay, with a line that says so`() {
        runBlocking { ShelfModelTest.keep(copies, listOf(row("Piranesi", percent = 41.0, author = null))) }
        fails(null)
        show()
        appears("These may be out of date. You're not connected.")
        cover("Piranesi, 41%").assertIsDisplayed()
    }

    @Test fun `when the service fails they stay too`() {
        runBlocking { ShelfModelTest.keep(copies, listOf(row("Piranesi", percent = 41.0, author = null))) }
        fails(500)
        show()
        appears("These may be out of date. Couldn't load your library.")
        cover("Piranesi, 41%").assertIsDisplayed()
    }

    @Test fun `a first start without a connection says so, and tries again`() {
        fails(null)
        show()
        appears("You're not connected. Connect to see your books.")
        page.everyTargetIsBigEnough()
        service.before = {}
        service.books = listOf(row("Emma", author = null))
        page.onNode(hasClickAction() and hasText("Try again")).performClick()
        appears("1 book")
        cover("Emma, 0%").assertIsDisplayed()
    }

    @Test fun `a library that can't be loaded never looks empty`() {
        fails(500)
        show()
        appears("Couldn't load your library.")
        page.onNodeWithText("Try again").assertIsDisplayed()
        page.onNodeWithText("Your library is empty.").assertDoesNotExist()
    }

    @Test fun `trying again shows that it's trying`() {
        fails(500)
        show()
        appears("Couldn't load your library.")
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        page.onNodeWithText("Try again").performClick()
        page.onNodeWithText("Couldn't load your library.").assertIsDisplayed()
        page.onNodeWithContentDescription("Try again").assertIsDisplayed()
        answer.complete(Unit)
        appears("Your library is empty.")
    }

    @Test fun `while a first load takes long, places for books show`() {
        service.before = { CompletableDeferred<Unit>().await() }
        show()
        page.waitUntil(5_000) { page.mainClock.advanceTimeBy(100); page.onAllNodes(hasContentDescription("Loading your library")).fetchSemanticsNodes().isNotEmpty() }
        page.onNodeWithText("Your library is empty.").assertDoesNotExist()
    }

    @Test fun `an empty library says so, and leads to Search`() {
        show()
        appears("Your library is empty.")
        page.onNodeWithText("Add a book").performClick()
        page.onNodeWithContentDescription("Add a book").performClick()
        assertEquals(listOf("", ""), finds)
        page.onNodeWithText("Import your books").performClick()
        assertEquals(1, imports)
    }

    @Test fun `imported books that wait to be checked are told of over the others`() {
        service.books = listOf(row("Emma", author = null))
        checks = 1
        show()
        appears("1 imported book to check")
        checks = 3
        appears("3 imported books to check")
        page.onNodeWithText("3 imported books to check").performClick()
        assertEquals(1, imports)
        checks = 0
        page.waitForIdle()
        page.onNodeWithText("imported", substring = true).assertDoesNotExist()
    }

    @Test fun `Discover is its other half, under the same head`() {
        service.books = listOf(row("Emma", author = null))
        show()
        appears("1 book")
        page.onNodeWithText("Discover").performClick()
        appears("Books for you")
        heading("Library").assertIsDisplayed()
        page.onNodeWithText("Discover").assertIsSelected()
        page.onNodeWithText("My books").performClick()
        appears("1 book")
    }

    @Test fun `pulling down asks again`() {
        service.books = listOf(row("Emma", author = null))
        show()
        appears("1 book")
        service.books = listOf(row("Emma", author = null), row("Circe", author = null))
        page.onNode(hasScrollToNodeAction()).performTouchInput { swipeDown(startY = top + 50, endY = bottom - 50, durationMillis = 600) }
        appears("2 books")
        assertEquals(2, service.asked.count { it == "library" })
    }

    @Test fun `a thousand books scroll to the last shelf and back`() {
        service.books = List(1000) { row("Book $it", listOf("reading", "finished", "want_to_read", "did_not_finish")[it % 4], author = null) }
        show()
        appears("1,000 books")
        for (shelf in listOf("Read", "Want to read", "Didn't finish")) {
            scrollTo(shelf)
            page.onNode(isHeading() and hasText(shelf) and hasText("250 books")).assertIsDisplayed()
        }
        page.runOnIdle { toTop.intValue++ }
        page.waitForIdle()
        heading("Library").assertIsDisplayed()
    }

    // Searching and narrowing

    private fun tap(what: String) = page.onNode(hasClickAction() and (hasText(what) or hasContentDescription(what))).performClick()
    private fun gone(what: String) = page.waitUntil(5_000) { page.waitForIdle(); page.onAllNodes(hasText(what) or hasContentDescription(what)).fetchSemanticsNodes().isEmpty() }
    private val box get() = page.onNode(hasSetTextAction())

    private fun mixed() {
        service.books = listOf(
            row("Piranesi", percent = 41.8, author = "Susanna Clarke"), row("Circe", "finished", 100.0, "Madeline Miller", rating = 9), row("Dune", "want_to_read", author = "Frank Herbert"),
            row("Emma", "finished", 100.0, "Jane Austen", finished = "2026-12-20"),
        )
        service.tags = mapOf("Dune" to listOf("beach"), "Emma" to listOf("beach", "school"))
    }

    @Test fun `a search opens in the name's place, narrows as you type, and closes`() {
        mixed()
        show()
        appears("All books")
        tap("Search your library")
        gone("All books")
        box.assertIsFocused().performTextInput("cla")
        appears("“cla”: 1 of 4 books")
        cover("Piranesi by Susanna Clarke, 41%").assertIsDisplayed()
        gone("Emma by Jane Austen")
        page.everyTargetIsBigEnough()
        tap("Clear the search")
        appears("Emma by Jane Austen")
        box.assertIsFocused()
        box.performTextInput("dune")
        appears("“dune”: 1 of 4 books")
        tap("Close search")
        appears("All books")
        appears("Emma by Jane Austen")
    }

    @Test fun `Back closes the search`() {
        mixed()
        show()
        appears("All books")
        tap("Search your library")
        box.performTextInput("dune")
        page.runOnIdle { page.activity.onBackPressedDispatcher.onBackPressed() }
        appears("All books")
        assertFalse(page.activity.isFinishing)
    }

    @Test fun `when none of your books match, Search has everything`() {
        mixed()
        show()
        appears("All books")
        tap("Search your library")
        box.performTextInput("middlemarch")
        appears("Nothing in your library matches.")
        page.onNodeWithText("Try clearing the filter.").assertDoesNotExist()
        tap("Search everything for “middlemarch”")
        box.performImeAction()
        assertEquals(listOf("middlemarch", "middlemarch"), finds)
        page.runOnIdle { library.status("finished") }
        appears("Try clearing the filter.")
        tap("Clear")
        appears("All books")
        appears("Emma by Jane Austen")
    }

    @Test fun `the keyboard's key only leaves when nothing matches`() {
        mixed()
        show()
        appears("All books")
        tap("Search your library")
        box.performTextInput("dune")
        appears("“dune”: 1 of 4 books")
        box.performImeAction()
        assertEquals(emptyList<String>(), finds)
    }

    @Test fun `no comics yet isn't a search that failed`() {
        mixed()
        show()
        appears("All books")
        page.runOnIdle { library.kind(BookKind.Comics) }
        appears("No comics here yet.")
        page.onNodeWithText("Comics: 0 of 4 books").assertIsDisplayed()
    }

    @Test fun `another order says so, and gives yours back`() {
        mixed()
        show()
        appears("All books")
        page.runOnIdle { library.arrange(LibraryArrangement(order = InsideOrder.Title)) }
        appears("Sorted by title")
        tap("Use My order")
        gone("Sorted by title")
    }

    // Shelves

    @Test fun `a shelf folds and opens again`() {
        mixed()
        show()
        appears("All books")
        val shelf = heading("Read").assert(hasStateDescription("Expanded"))
        shelf.performClick()
        gone("Emma by Jane Austen")
        heading("Read").assert(hasStateDescription("Collapsed")).assert(hasText("2 books")).performClick()
        appears("Emma by Jane Austen")
        page.runOnIdle { library.status("finished") }
        appears("Read: 2 of 4 books")
        heading("Read").assertHasNoClickAction()
    }

    @Test fun `two spellings of a writer are two shelves, each folded on its own`() {
        service.books = listOf("George R.R. Martin", "George R. R. Martin").flatMap { who -> (1..2).map { row("${who.length} no. $it", "finished", 100.0, who) } }
        show()
        appears("All books")
        page.runOnIdle { library.group(GroupBy.Author) }
        appears("George R.R. Martin")
        heading("George R. R. Martin").performClick()
        gone("19 no. 1 by George R. R. Martin")
        heading("George R. R. Martin").assert(hasStateDescription("Collapsed"))
        heading("George R.R. Martin").assert(hasStateDescription("Expanded"))
    }

    @Test fun `as a list, with who wrote them and when you finished`() {
        mixed()
        show()
        appears("All books")
        page.runOnIdle { library.show(Layout.List) }
        appears("Finished Dec 20, 2026")
        for (says in listOf("Piranesi", "Circe", "Emma", "Dune")) scrollTo(says).also { page.onNode(hasClickAction() and hasText(says)).assertIsDisplayed().performClick() }
        assertEquals(listOf("Piranesi", "Circe", "Emma", "Dune").map { "book-$it" }, opened)
        page.onNode(hasClickAction() and hasText("Circe") and hasText("Madeline Miller") and hasContentDescription("4.5 stars")).assertIsDisplayed()
        page.onNode(hasClickAction() and hasText("Piranesi") and hasText("41%")).assertIsDisplayed()
        page.everyTargetIsBigEnough()
    }

    // Filter and view

    private val options get() = page.onNodeWithContentDescription("Filter and view")
    private fun within(group: String, choice: String) = page.onNode(hasClickAction() and hasText(choice) and hasAnyAncestor(hasContentDescription(group)))

    @Test fun `the options narrow, group and sort at once`() {
        mixed()
        show()
        appears("All books")
        options.assert(hasStateDescription("Covers, grouped by status")).performClick()
        appears("Status")
        page.onNodeWithText("Type").assertDoesNotExist()
        page.onNodeWithText("Clear filter").assertDoesNotExist()
        within("Status", "Any").assertIsSelected()
        within("Status", "Read").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); library.view.value?.shown == 2 }
        within("Status", "Read").assertIsSelected()
        within("Your tags", "beach 2").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); library.view.value?.shown == 1 }
        page.onNodeWithText("Clear filter").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); library.view.value?.narrowed == false }
        within("Show as", "List").performScrollTo().performClick()
        within("Group by", "Year read").performScrollTo().performClick()
        within("Sort by", "Title").performScrollTo().performClick()
        page.waitUntil(5_000) { page.waitForIdle(); library.view.value?.arrangement == LibraryArrangement(GroupBy.Year, InsideOrder.Title) }
        within("Sort by", "Title").assertIsSelected()
        within("Group by", "Series").performClick()
        appears("Each series is in reading order.")
        page.everyTargetIsBigEnough()
        page.onNodeWithContentDescription("Close").performClick()
        gone("Group by")
        options.assert(hasStateDescription("List, grouped by series"))
    }

    @Test fun `the options say what's narrowing`() {
        mixed()
        show()
        appears("All books")
        page.runOnIdle { library.status("finished") }
        appears("Read: 2 of 4 books")
        options.assert(hasStateDescription("Showing Read. Covers, grouped by status"))
    }

    @Test fun `with books and comics there's a type to pick, and without tags no tags`() {
        service.books = listOf(row("Emma"), row("Maus").let { it.copy(book = it.book.copy(comicKind = "graphic_novel")) })
        show()
        appears("All books")
        options.performClick()
        appears("Type")
        page.onNodeWithText("Your tags").assertDoesNotExist()
        within("Type", "Comics").performClick()
        page.waitUntil(5_000) { page.waitForIdle(); library.view.value?.shown == 1 }
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `where there's room a name stands beside its choices`() {
        mixed()
        show()
        appears("All books")
        options.performClick()
        appears("Status")
        val name = page.onNode(hasText("Status") and !hasClickAction()).getUnclippedBoundsInRoot()
        val any = within("Status", "Any").getUnclippedBoundsInRoot()
        assertTrue("$name $any", any.left > name.right && any.top < name.bottom)
    }

    @Test @Config(qualifiers = "w360dp-h640dp-xhdpi", fontScale = 2f)
    fun `with the largest text everything can still be reached`() {
        mixed()
        show()
        appears("All books")
        page.everyTargetIsBigEnough()
        options.performClick()
        appears("Status")
        within("Sort by", "Rating").performScrollTo().performClick()
        page.everyTargetIsBigEnough()
    }
}
