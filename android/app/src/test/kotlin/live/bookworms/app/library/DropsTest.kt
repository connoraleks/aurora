package live.bookworms.app.library

import java.io.File
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.GroupBy
import live.bookworms.rules.InsideOrder
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.SectionMove
import live.bookworms.rules.ShelfOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What letting a carried book go does: first what's decided, then what comes of it. */
class DropsTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val rows = listOf(
        row("r1"), row("r2", updated = "2026-11-01T10:00:00Z"), row("w1", "want_to_read"), row("w2", "want_to_read"), row("w3", "want_to_read"),
        row("s1", "want_to_read").copy(stackId = "t1", stackPlace = 1), row("s2", "want_to_read").copy(stackId = "t1", stackPlace = 2),
        row("f1", "finished", 100.0, finished = "2026-05-03"), row("f2", "finished", 100.0, finished = "2025-02-01"),
    )
    private val shelves = listOf(MyShelf("cozy", "Cozy", null, listOf("w1", "r1", "f1")), MyShelf("rain", "Rain", null, listOf("w2")))
    private val asked = Asked(rows, shelves = shelves, stacks = mapOf("t1" to "Beach"))

    // Decided

    private fun view(change: Asked.() -> Asked = { this }) = Layouter().view(asked.change(), rows)
    private fun LibraryView.section(key: String) = sections.single { it.key == key }
    private fun LibraryView.on(key: String, id: String? = null) = section(key).let { section ->
        Spot.On(section, id?.let { section.on.single { placed -> if (placed is Placed.One) placed.standing.row.id == id else (placed as Placed.Stacked).stack.own == id } })
    }

    private fun LibraryView.let(id: String, spot: Spot, x: Double = 0.1, y: Double = 0.5) = drop(rows.single { it.id == id }, spot, x, y, "2026-12-30")

    @Test fun `in your order a book goes beside another on its shelf`() {
        val view = view()
        val want = view.section("want_to_read")
        assertEquals(Drop.Beside(want, "w2", after = false), view.let("w1", view.on("want_to_read", "w2"), x = 0.1))
        assertEquals(Drop.Beside(want, "w2", after = true), view.let("w1", view.on("want_to_read", "w2"), x = 0.9))
        assertNull("on itself", view.let("w1", view.on("want_to_read", "w1"), x = 0.5))
        assertNull("in a gap of its own shelf", view.let("w1", view.on("want_to_read")))
    }

    @Test fun `on the middle of a book with the same status it stacks`() {
        val view = view()
        assertEquals(Drop.Together(rows.single { it.id == "w2" }), view.let("w1", view.on("want_to_read", "w2"), x = 0.5))
        assertEquals("another status moves there", Drop.Move(view.section("want_to_read"), SectionMove.Status("want_to_read")), view.let("r1", view.on("want_to_read", "w2"), x = 0.5))
        val narrowed = view { copy(query = "w") }
        assertNull(narrowed.let("w1", narrowed.on("want_to_read", "w2"), x = 0.5))
        val list = view { copy(layout = Layout.List) }
        assertEquals("a row goes by height", Drop.Beside(list.section("want_to_read"), "w2", after = true), list.let("w1", list.on("want_to_read", "w2"), x = 0.5, y = 0.9))
    }

    @Test fun `a stack takes books of its status`() {
        val view = view()
        val stack = view.on("want_to_read", "t1")
        assertEquals(Drop.Into((stack.placed as Placed.Stacked).stack), view.let("w1", stack))
        assertEquals(Drop.Refused("Stacks hold books with one status, like all Read."), view.let("r1", stack))
        assertNull("it's in there", view.let("s1", stack))
    }

    @Test fun `another section moves it there`() {
        val view = view()
        assertEquals(Drop.Move(view.section("reading"), SectionMove.Status("reading")), view.let("w1", view.on("reading")))
        assertEquals(Drop.Move(view.section("finished"), SectionMove.AskDay("2026-12-30")), view.let("w1", view.on("finished", "f1"), x = 0.5))
        val years = view { copy(arrangement = LibraryArrangement(GroupBy.Year)) }
        assertEquals(Drop.Move(years.section("finished-2025"), SectionMove.AskDay("2025-05-03")), years.let("f1", years.on("finished-2025")))
        val narrowed = view { copy(query = "1") }
        assertEquals("also in a search", Drop.Move(narrowed.section("reading"), SectionMove.Status("reading")), narrowed.let("w1", narrowed.on("reading")))
    }

    @Test fun `a shelf of yours takes it, by its name or its section`() {
        val view = view()
        assertEquals(Drop.OnShelf("cozy", "Cozy"), view.let("w2", Spot.Pill("cozy", "Cozy")))
        val byShelf = view { copy(arrangement = LibraryArrangement(GroupBy.Shelves)) }
        assertEquals(Drop.OnShelf("cozy", "Cozy", byShelf.section("shelf-cozy")), byShelf.let("w2", byShelf.on("shelf-cozy", "w1"), x = 0.5))
        assertEquals("on its own shelf it moves", Drop.Beside(byShelf.section("shelf-cozy"), "r1", after = false), byShelf.let("w1", byShelf.on("shelf-cozy", "r1")))
        assertEquals("nothing stacks there", Drop.Beside(byShelf.section("shelf-cozy"), "r1", after = true), byShelf.let("w1", byShelf.on("shelf-cozy", "r1"), x = 0.55))
    }

    @Test fun `in another order it goes back, and says why`() {
        val view = view { copy(arrangement = LibraryArrangement(order = InsideOrder.Title)) }
        val want = view.section("want_to_read")
        val offer = view.arrangement.offer()!!
        assertEquals(Drop.Back(want, "w2", false, offer.why, "Use My order", LibraryArrangement(), places = true), view.let("w1", view.on("want_to_read", "w2")))
        val byAuthor = view { copy(arrangement = LibraryArrangement(GroupBy.Author)) }
        val author = byAuthor.sections.single { it.books.any { book -> book.row.id == "f1" } }
        val back = byAuthor.let("f1", byAuthor.on(author.key, "f2")) as Drop.Back
        assertEquals("Grouped by author" to "Group by Status", back.why to back.button)
        assertFalse(back.places)
        val open = view { copy(shelf = "cozy", shelfOrder = ShelfOrder.Title) }
        val onShelf = open.let("w1", open.on("shelf-cozy", "r1")) as Drop.Back
        assertEquals(ShelfOrder.Title.note to null, onShelf.why to onShelf.arrangement)
        val narrowed = view { copy(query = "w", arrangement = LibraryArrangement(order = InsideOrder.Title)) }
        assertNull(narrowed.let("w1", narrowed.on("want_to_read", "w2")))
    }

    @Test fun `an open shelf in your order moves its books, and nothing moves while you pick`() {
        val open = view { copy(shelf = "cozy") }
        assertEquals(Drop.Beside(open.section("shelf-cozy"), "f1", after = false), open.let("w1", open.on("shelf-cozy", "f1")))
        val picking = view { copy(picked = emptySet()) }
        assertNull(picking.let("w1", picking.on("reading")))
        assertNull(picking.let("w1", Spot.Pill("rain", "Rain")))
    }

    // Done

    private val service = FakeBackend().apply {
        books = this@DropsTest.rows
        mine = shelves
        stacks = mapOf("t1" to "Beach")
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME) { 0 }) }
    private val actions by lazy { main.kept(BookActions(service, shelf, notes)) }
    private val mine by lazy { main.kept(MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes)) }
    private val stacks by lazy { main.kept(StackStore(service, shelf, actions, copies, ME, notes)) }
    private val library by lazy { main.kept(LibraryModel(service, shelf, main.kept(TagStore(service, copies, ME)), mine.all, stacks.names, copies, ME, EmptyCoroutineContext)) }
    private val drops by lazy { main.kept(Drops(library, shelf, mine, stacks, actions)) }
    private val days = mutableListOf<Pair<String, String>>()

    private suspend fun until(what: () -> Boolean) = withTimeout(5_000) { while (!what()) delay(5) }

    private fun opened(arrangement: LibraryArrangement = LibraryArrangement(), work: suspend CoroutineScope.() -> Unit) = runBlocking {
        shelf.load()
        mine.load()
        stacks.load()
        until { library.view.value?.shelves?.size == 2 && library.view.value!!.sections.any { section -> section.on.any { it is Placed.Stacked } } }
        library.arrange(arrangement)
        until { service.asked.any { it.startsWith("automaticStackNames") } }
        service.asked.clear()
        work()
    }

    private suspend fun letGo(id: String, x: Double = 0.1, spot: LibraryView.() -> Spot): Outcome {
        val view = library.view.value!!
        val row = shelf.row(id)!!
        return drops.run(view.drop(row, view.spot(), x, 0.5, "2026-12-30")!!, row) { asked, day -> days += asked.id to day }
    }

    private fun changes() = service.asked.filterNot { question -> listOf("library", "shelves", "stackNames", "automaticStackNames", "undoPoint", "shelfBooks").any { question.startsWith(it) } }
    private fun note() = notes.now.value?.run { text to button }

    @Test fun `the whole shelf's order is sent, with what's in a stack`() = opened {
        letGo("w3") { on("want_to_read", "w1") }
        assertEquals(listOf("orderLibrary w3,w1,w2,s1,s2"), changes().map { it.sortedStacks() })
        assertEquals("w3", library.view.value!!.section("want_to_read").books.first().row.id)
    }

    /** Where the stack's books stand among the others isn't what this is about. */
    private fun String.sortedStacks() = substringBefore(' ') + " " + substringAfter(' ').split(",").partition { !it.startsWith("s") }.run { first + second.sorted() }.joinToString(",")

    @Test fun `it's made from how the books stand when it's let go`() = opened {
        val view = library.view.value!!
        val row = shelf.row("w3")!!
        val drop = view.drop(row, view.on("want_to_read", "w1"), 0.1, 0.5, "2026-12-30")!!
        shelf.changed("w2") { it.on("reading") }
        until { library.view.value!!.section("reading").books.size == 3 }
        drops.run(drop, row) { _, _ -> }
        assertEquals(listOf("orderLibrary w3,w1,s1,s2"), changes().map { it.sortedStacks() })
        service.asked.clear()
        shelf.changed("w1") { it.on("reading") }
        until { library.view.value!!.section("reading").books.size == 4 }
        assertEquals("the one it went beside is gone", Outcome.Saved, drops.run(drop, row) { _, _ -> })
        service.books = service.books.filter { it.id != "w3" }
        shelf.refresh()
        service.asked.clear()
        assertEquals(Outcome.Saved, drops.run(Drop.Move(view.section("reading"), SectionMove.Status("reading")), row) { _, _ -> })
        assertEquals(emptyList<String>(), changes())
    }

    @Test fun `it sends no order of only the books a search found`() = opened {
        val view = library.view.value!!
        val row = shelf.row("w3")!!
        val drop = view.drop(row, view.on("want_to_read", "w1"), 0.1, 0.5, "2026-12-30")!!
        library.search("w")
        until { library.view.value!!.narrowed }
        assertEquals(Outcome.Saved, drops.run(drop, row) { _, _ -> })
        assertEquals(emptyList<String>(), changes())
    }

    @Test fun `Read has an order of its own, a year has the library's, and a shelf keeps its own`() {
        opened {
            letGo("f2") { on("finished", "f1") }
            assertEquals(listOf("orderRead f2,f1"), changes())
        }
    }

    @Test fun `a shelf keeps its order, in the Library and when it's open`() = opened(LibraryArrangement(GroupBy.Shelves)) {
        letGo("f1") { on("shelf-cozy", "w1") }
        library.openShelf("cozy")
        until { library.view.value!!.shelf != null }
        letGo("r1") { on("shelf-cozy", "f1") }
        assertEquals(listOf("orderBooks cozy f1,w1,r1", "orderBooks cozy r1,f1,w1"), changes())
    }

    @Test fun `it stacks, joins a stack, or is told why not`() = opened {
        letGo("w1", x = 0.5) { on("want_to_read", "w2") }
        assertTrue("the one it's let go on first: ${changes()}", changes().any { it.startsWith("stackBooks w2,w1") })
        assertEquals(shelf.row("w2")!!.stackId!!, shelf.row("w1")!!.stackId)
        letGo("w3") { on("want_to_read", "t1") }
        assertEquals("t1", shelf.row("w3")!!.stackId)
        service.asked.clear()
        letGo("r1") { on("want_to_read", "t1") }
        assertEquals("Stacks hold books with one status, like all Read." to "Undo", note())
        assertNull(notes.now.value!!.undo)
        assertEquals(emptyList<String>(), changes())
    }

    @Test fun `it moves, asks the day, or goes on a shelf`() = opened {
        letGo("w1") { on("reading") }
        assertEquals("reading", shelf.row("w1")!!.status)
        assertEquals("Moved to Reading now" to "Undo", note())
        letGo("w2") { on("finished") }
        assertEquals(listOf("w2" to "2026-12-30"), days)
        letGo("w3") { Spot.Pill("cozy", "Cozy") }
        assertTrue("w3" in mine.all.value!!.single { it.id == "cozy" }.books)
        service.before = { if (it.startsWith("setStatus")) throw BackendError(500, "", "") }
        assertTrue(letGo("w1") { on("want_to_read") } is Outcome.Failed)
        assertEquals("reading", shelf.row("w1")!!.status)
    }

    @Test fun `without a day it says where, and Undo brings the day back`() {
        service.books = rows + row("f0", "finished", 100.0)
        opened(LibraryArrangement(GroupBy.Year)) {
            letGo("f1") { on("finished-undated") }
            assertNull(shelf.row("f1")!!.finishedOn)
            val said = notes.now.value!!.text
            assertTrue(said, said.startsWith("Moved to Read"))
            notes.undo()
            until { shelf.row("f1")!!.finishedOn == "2026-05-03" }
            letGo("f1") { on("finished-undated") }
            service.before = { if (it.startsWith("undo f1")) throw BackendError(null, "offline", "") }
            notes.undo()
            until { notes.now.value != null }
            assertNull("it isn't taken for undone", shelf.row("f1")!!.finishedOn)
        }
    }

    @Test fun `the note's button changes to your order and puts it where it was let go`() = opened(LibraryArrangement(order = InsideOrder.Title)) {
        letGo("w3") { on("want_to_read", "w1") }
        assertEquals(emptyList<String>(), changes())
        assertEquals("Use My order", note()!!.second)
        assertTrue(note()!!.first, note()!!.first.endsWith(", so it went back."))
        notes.undo()
        until { note()?.first == "Now in My order" }
        assertEquals(InsideOrder.Mine, library.view.value!!.arrangement.order)
        assertEquals("orderLibrary w3,w1", changes().single().sortedStacks().take("orderLibrary w3,w1".length))
    }

    @Test fun `it only changes the order when something else is open by then`() = opened(LibraryArrangement(order = InsideOrder.Title)) {
        letGo("w3") { on("want_to_read", "w1") }
        library.search("w")
        until { library.view.value!!.narrowed }
        notes.undo()
        until { library.view.value!!.arrangement.order == InsideOrder.Mine }
        assertEquals(emptyList<String>(), changes())
        assertNull(notes.now.value)
    }

    @Test fun `on an open shelf the button uses the shelf's own order`() = opened {
        library.openShelf("cozy")
        library.sortShelf(ShelfOrder.Title)
        until { library.view.value!!.shelf?.order == ShelfOrder.Title }
        letGo("w1") { on("shelf-cozy", "f1") }
        assertEquals("Use My order", note()!!.second)
        notes.undo()
        until { note()?.first == "Now in My order" }
        assertEquals(listOf("orderBooks cozy r1,w1,f1"), changes())
    }

    @Test fun `grouped another way the button groups by status, and moves nothing`() = opened(LibraryArrangement(GroupBy.Author)) {
        letGo("f1") { on(sections.single { it.books.any { book -> book.row.id == "f1" } }.key, "f2") }
        assertEquals("Grouped by author, so it went back." to "Group by Status", note())
        notes.undo()
        until { library.view.value!!.arrangement.by == GroupBy.Status }
        assertEquals(emptyList<String>(), changes())
    }
}
