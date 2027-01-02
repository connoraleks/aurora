package live.bookworms.app.friends

import androidx.activity.ComponentActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.TheirBookcase
import live.bookworms.app.data.TheirReading
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.library.Layout
import live.bookworms.app.library.LibraryView
import live.bookworms.app.library.LocalBookMenu
import live.bookworms.app.library.LocalTheirs
import live.bookworms.app.library.Placed
import live.bookworms.app.library.ShelfDoors
import live.bookworms.app.library.Theirs
import live.bookworms.app.library.pretendMenu
import live.bookworms.app.library.row
import live.bookworms.app.library.shelfRoom
import live.bookworms.app.library.shelves
import live.bookworms.app.search.CatalogMoves
import live.bookworms.rules.BookKind
import live.bookworms.rules.ShelfOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Somebody's books on the shelves they chose. */
class TheirBooksTest {
    private val now = row("Now", "reading", 40.0)
    private val dune = row("Dune", "finished", finished = "2026-03-01", author = "Frank Herbert").inSeries("Dune", 1.0)
    private val messiah = row("Dune Messiah", "finished", finished = "2025-05-01", author = "Frank Herbert").inSeries("Dune", 2.0)
    private val emma = row("Emma", "finished", finished = "2026-01-01", author = "Jane Austen")
    private val saga = row("Saga", "want_to_read", author = "Brian Vaughan").let { it.copy(book = it.book.copy(comicKind = "graphic_novel")) }
    private val all = listOf(now, dune, messiah, emma, saga)

    private fun ShelfRow.inSeries(name: String, place: Double) = copy(book = book.copy(seriesName = name, seriesPosition = place))

    private fun view(bookcase: TheirBookcase = TheirBookcase(), look: TheirLook = TheirLook(), books: List<ShelfRow> = all, shelves: List<MyShelf> = emptyList(), stacks: Map<String, String> = emptyMap()) =
        TheirBooks().view(TheirReading(books, shelves, stacks, bookcase), look)

    private fun LibraryView.says() = sections.map { section -> section.title to section.on.map { if (it is Placed.One) it.standing.row.id else "[${(it as Placed.Stacked).stack.name}]" } }

    @Test fun `they stand as their owner chose, whatever yours do`() {
        assertEquals(listOf("Reading now", "Read in 2026", "Read in 2025", "Want to read"), view(TheirBookcase(arrange = "year")).sections.map { it.title })
        assertEquals("a way this version doesn't know", listOf("Reading now", "Want to read", "Read"), view(TheirBookcase(arrange = "moon")).sections.map { it.title }.sortedBy { listOf("Reading now", "Want to read", "Read").indexOf(it) })
        assertEquals(listOf("Reading now", "Frank Herbert", "One book each", "Want to read"), view(TheirBookcase(arrange = "author")).sections.map { it.title })
    }

    @Test fun `what they pinned comes first`() {
        val keys = view(TheirBookcase(arrange = "author")).sections.map { it.key }
        val pinned = view(TheirBookcase(arrange = "author", pinned = listOf(keys.last(), "author-nobody"))).sections.map { it.key }
        assertEquals(listOf(keys.last()) + keys.dropLast(1), pinned)
    }

    @Test fun `no year stands on a shelf when they hide their dates`() {
        val hidden = view(TheirBookcase(arrange = "year", showDates = false), books = all.map { it.copy(finishedOn = null) })
        assertFalse(hidden.says().toString(), hidden.sections.any { it.title.contains("20") || it.title.contains("unknown") })
        assertEquals(3, hidden.sections.single { it.title == "Read" }.books.size)
    }

    @Test fun `their stacks stand in the whole bookcase alone`() {
        val stacked = all.map { if (it.id == "Emma" || it.id == "Dune") it.copy(stackId = "s1") else it }
        val stacks = mapOf("s1" to "Loved")
        assertTrue(view(books = stacked, stacks = stacks).says().toString(), view(books = stacked, stacks = stacks).says().any { "[Loved]" in it.second })
        assertFalse(view(look = TheirLook(kind = BookKind.Books), books = stacked, stacks = stacks).says().any { "[Loved]" in it.second })
        assertFalse(view(look = TheirLook(shelf = "f"), books = stacked, stacks = stacks, shelves = listOf(MyShelf("f", "Favorites", null, listOf("Emma", "Dune")))).says().any { "[Loved]" in it.second })
        assertEquals("one without a name isn't there", view().says(), view(books = stacked).says())
    }

    @Test fun `a series is one stack when they stack series`() {
        assertTrue(view(TheirBookcase(stackSeries = true)).says().any { "[Dune]" in it.second })
        assertTrue("among their books alone too", view(TheirBookcase(stackSeries = true), TheirLook(kind = BookKind.Books)).says().any { "[Dune]" in it.second })
    }

    @Test fun `one shelf of theirs, sorted as you like`() {
        val shelves = listOf(MyShelf("f", "Favorites", "The best", listOf("Emma", "gone", "Dune", "Saga")), MyShelf("g", "Favorites", null, emptyList()))
        val open = view(look = TheirLook(shelf = "f", order = ShelfOrder.Title), shelves = shelves)
        assertEquals(listOf("Favorites" to listOf("Dune", "Emma", "Saga")), open.says())
        assertEquals("The best", open.shelf?.description)
        assertEquals(listOf(3, 0), open.shelves.map { it.books })
        assertEquals("one they took away is all of them again", view().says(), view(look = TheirLook(shelf = "z"), shelves = shelves).says())
    }

    @Test fun `their comics alone`() {
        val shelves = listOf(MyShelf("f", "Favorites", null, listOf("Emma", "Saga")))
        val comics = view(look = TheirLook(kind = BookKind.Comics), shelves = shelves)
        assertEquals(listOf("Want to read" to listOf("Saga")), comics.says())
        assertTrue(comics.offersKind)
        assertEquals(1, comics.books)
        assertEquals("the menu counts what shows", listOf(1), comics.shelves.map { it.books })
        assertEquals(5, view(shelves = shelves).books)
    }

    @Test fun `a status this version doesn't know is left out`() = assertEquals(view().says(), view(books = all + row("Odd", "paused")).says())

    @Test fun `what you folded stays folded, but not on one shelf`() {
        val shelves = listOf(MyShelf("f", "Favorites", null, listOf("Emma")))
        assertEquals(listOf("reading"), view(look = TheirLook(folded = listOf("reading"))).sections.filter { it.folded }.map { it.key })
        assertFalse(view(look = TheirLook(folded = listOf("shelf-f"), shelf = "f"), shelves = shelves).sections.single().folded)
    }

    @Test fun `spines are laid out for spines`() {
        assertTrue(view(look = TheirLook(layout = Layout.Spines)).sections.all { it.key == "reading" || it.spines.isNotEmpty() })
        assertTrue(view().sections.all { it.spines.isEmpty() })
    }
}

/** What a held book of theirs offers. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class TheirBookMenuTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val theirs = listOf(row("Emma", "finished", rating = 10).copy(id = "their emma"), row("Dune", "reading", 30.0, id = "their dune").copy(stackId = "s1"), row("Kim", "reading", id = "their kim").copy(stackId = "s1"), row("Ida", "want_to_read", id = "their ida"))
    private val mine = row("Emma", "want_to_read").copy(id = "my emma")
    private val asked = mutableListOf<String>()

    private fun shows(layout: Layout, own: List<ShelfRow> = listOf(mine), knows: Boolean = true) {
        val view = TheirBooks().view(TheirReading(theirs, stacks = mapOf("s1" to "Sea")), TheirLook(layout = layout))
        val moves = CatalogMoves.None
        page.setContent {
            BookWormsTheme {
                CompositionLocalProvider(LocalBookMenu provides pretendMenu(knows = knows) { asked += it }, LocalTheirs provides Theirs { id -> own.find { it.bookId == id } }) {
                    val room = shelfRoom(380.dp, emptyMap())
                    Box(Modifier.padding(15.dp)) { LazyVerticalGrid(GridCells.Fixed(room.columns)) { shelves(view, room, moves, ShelfDoors({ asked += "open $it" }, { asked += "stack" })) } }
                }
            }
        }
        page.waitForIdle()
    }

    private fun book(title: String) = page.onNode(hasClickAction() and (hasContentDescription(title, substring = true) or hasText(title, substring = true)) and !hasContentDescription("options", substring = true, ignoreCase = true))

    @Test fun `it's the menu of your own copy`() {
        shows(Layout.Covers)
        book("Emma").performTouchInput { longClick() }
        page.waitForIdle()
        page.onNode(hasText("Log progress") and hasAnyAncestor(isPopup())).performClick()
        assertEquals(listOf("log my emma"), asked)
    }

    private fun offered() = page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().map { it.config[SemanticsProperties.Text].first().text }

    private val short = listOf("Want to read", "Reading now", "Read", "Recommend to a friend", "Share")

    @Test fun `without one it's what gets you the book`() {
        shows(Layout.Covers)
        book("Ida").performTouchInput { longClick() }
        page.waitForIdle()
        assertEquals(short, offered())
        page.onNode(hasText("Want to read") and hasAnyAncestor(isPopup())).performClick()
        assertEquals("and the book itself stays shut", listOf("add Ida to want_to_read"), asked)
    }

    @Test fun `and so does the button beside it in a list`() {
        shows(Layout.List)
        page.onNode(hasContentDescription("More options for Ida")).performClick()
        assertEquals(short, offered())
        page.onNode(hasText("Recommend to a friend") and hasAnyAncestor(isPopup())).performClick()
        assertEquals(listOf("recommend Ida"), asked)
    }

    @Test fun `as long as nobody knows what's yours there's none`() {
        shows(Layout.List, own = emptyList(), knows = false)
        assertFalse(SemanticsActions.OnLongClick in book("Emma").fetchSemanticsNode().config)
        assertEquals(0, page.onAllNodes(hasContentDescription("options", substring = true, ignoreCase = true)).fetchSemanticsNodes().size)
        book("Emma").performClick()
        assertEquals(listOf("open book-Emma"), asked)
    }

    @Test fun `their stacks are theirs`() {
        shows(Layout.List)
        assertFalse(SemanticsActions.OnLongClick in book("Sea").fetchSemanticsNode().config)
        assertEquals(0, page.onAllNodes(hasContentDescription("Options for the stack", substring = true)).fetchSemanticsNodes().size)
        book("Sea").performClick()
        assertEquals(listOf("stack"), asked)
    }
}
