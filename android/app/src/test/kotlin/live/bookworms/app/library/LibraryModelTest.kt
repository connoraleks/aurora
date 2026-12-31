package live.bookworms.app.library

import java.io.File
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GenreFill
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.BookKind
import live.bookworms.rules.GroupBy
import live.bookworms.rules.InsideOrder
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.ShelfAudience
import live.bookworms.rules.ShelfOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class LibraryModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply {
        books = listOf(
            row("Piranesi", percent = 41.0, author = "Susanna Clarke"), row("Circe", "finished", 100.0, finished = "2026-05-01", rating = 8),
            row("Emma", "finished", 100.0, finished = "2025-05-01", rating = 10), row("Dune", "want_to_read"), row("Maus", "want_to_read").book { copy(comicKind = "graphic_novel") },
        )
        tags = mapOf("Circe" to listOf("beach"), "Dune" to listOf("Beach", "Mom's"))
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME) { 0 }) }
    private val tags by lazy { main.kept(TagStore(service, copies, ME)) }

    private val mine by lazy { main.kept(MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, Notes())) }

    private fun ShelfRow.book(change: ShelfRow.Book.() -> ShelfRow.Book) = copy(book = book.change())
    private fun inSeries(title: String, status: String, position: Double) =
        row(title, status).book { copy(seriesName = "The Stormlight Archive", seriesPosition = position, seriesCount = 10, series = JsonPrimitive("997")) }

    private suspend fun until(what: () -> Boolean) = withTimeout(5_000) { while (!what()) delay(5) }

    private suspend fun model(left: String? = null): LibraryModel {
        shelf.load()
        tags.load()
        mine.load()
        val model = main.kept(LibraryModel(service, shelf, tags, mine.all, MutableStateFlow(null), copies, ME, EmptyCoroutineContext))
        left?.let(model::back)
        until { model.view.value != null }
        return model
    }

    private val LibraryModel.now get() = view.value!!
    private fun LibraryModel.standing() = now.sections.associate { section -> section.title to section.books.map { it.row.id } }

    @Test fun `every book on its shelf, by status until you say otherwise`() = runBlocking {
        val model = model()
        assertEquals(mapOf("Reading now" to listOf("Piranesi"), "Read" to listOf("Circe", "Emma"), "Want to read" to listOf("Dune", "Maus")), model.standing())
        assertEquals(listOf("1 book", "2 books", "2 books"), model.now.sections.map { it.count })
        assertEquals(LibraryArrangement(), model.now.arrangement)
        assertEquals(Layout.Covers, model.now.layout)
        assertFalse(model.now.narrowed)
        assertNull(model.now.offer)
        assertEquals(5, model.now.total)
    }

    @Test fun `a search narrows as you type, and says how far`() = runBlocking {
        val model = model()
        model.search("")
        assertEquals("open, with nothing typed", "" to false, model.words.value to model.now.narrowed)
        model.search("clar")
        assertEquals(mapOf("Reading now" to listOf("Piranesi")), model.standing())
        assertEquals("“clar”: 1 of 5 books", model.now.note)
        assertNull(model.now.filterName)
        model.status("finished")
        assertEquals(emptyMap<String, Any>(), model.standing())
        assertEquals("“clar”, Read: 0 of 5 books", model.now.note)
        model.closeSearch()
        assertEquals("Read: 2 of 5 books", model.now.note)
        model.clear()
        assertEquals(null to 5, model.words.value to model.now.shown)
    }

    @Test fun `by type and by tag, one of yours in any spelling`() = runBlocking {
        val model = model()
        assertTrue(model.now.offersKind)
        assertEquals(listOf("beach" to 2, "Mom's" to 1), model.now.tags.map { it.tag to it.books })
        model.kind(BookKind.Comics)
        assertEquals(mapOf("Want to read" to listOf("Maus")), model.standing())
        assertEquals("1 comic", model.now.sections.single().count)
        model.kind(null)
        model.tag("BEACH")
        assertEquals(mapOf("Read" to listOf("Circe"), "Want to read" to listOf("Dune")), model.standing())
        assertEquals("beach: 2 of 5 books", model.now.note)
    }

    @Test fun `a filter is let go of once nothing of yours can be behind it`() = runBlocking {
        val model = model()
        model.tag("Mom's")
        tags.remove("Dune", "Mom's")
        assertFalse(model.now.narrowed)
        assertEquals(5, model.now.shown)
        model.kind(BookKind.Comics)
        shelf.gone("Maus")
        assertTrue("the last comic left, and the page still says what it shows", model.now.narrowed && model.now.offersKind)
        assertEquals("Comics: 0 of 4 books", model.now.note)
    }

    @Test fun `grouped, sorted and shown the way you picked, also the next time`() = runBlocking {
        val first = model()
        first.arrange(LibraryArrangement(GroupBy.Year, InsideOrder.Title))
        first.show(Layout.List)
        first.fold("finished-2025")
        assertEquals("Sorted by title" to "Use My order", first.now.offer?.run { why to button })
        assertEquals(listOf("Reading now", "Read in 2026", "Read in 2025", "Want to read"), first.now.sections.map { it.title })
        assertEquals(listOf("finished-2025"), first.now.sections.filter { it.folded }.map { it.key })
        until { File(folder.root, "copies/$ME").list().orEmpty().any { "view" in it } }
        delay(50)
        val next = model()
        assertEquals(listOf(first.now.arrangement, Layout.List), listOf(next.now.arrangement, next.now.layout))
        assertEquals(listOf("finished-2025"), next.now.sections.filter { it.folded }.map { it.key })
        next.fold("finished-2025")
        assertTrue(next.now.sections.none { it.folded })
    }

    @Test fun `what you pick while the shelves are still being laid out isn't lost`() = runBlocking {
        val model = model()
        model.group(GroupBy.Series)
        model.group(GroupBy.Year)
        model.sort(InsideOrder.Title)
        assertEquals(LibraryArrangement(GroupBy.Year, InsideOrder.Title), model.now.arrangement)
        model.group(GroupBy.Series)
        model.sort(InsideOrder.Title)
        assertEquals("a series is always in reading order", LibraryArrangement(GroupBy.Series, InsideOrder.Title).normalized, model.now.arrangement)
    }

    @Test fun `nothing is folded away from a search, and nothing is offered there`() = runBlocking {
        val model = model()
        model.fold("finished")
        model.arrange(LibraryArrangement(order = InsideOrder.Title))
        assertTrue(model.now.folds)
        model.status("finished")
        assertFalse(model.now.folds || model.now.sections.any { it.folded })
        assertNull(model.now.offer)
        model.status(null)
        assertTrue(model.now.sections.single { it.key == "finished" }.folded)
        model.arrange(LibraryArrangement(GroupBy.Author, InsideOrder.Title))
        assertNull("another grouping is no order of yours to go back to", model.now.offer)
    }

    @Test fun `what was open comes back after Android closed the app, and only then`() = runBlocking {
        val model = model()
        model.search("e")
        model.status("finished")
        model.select()
        model.pick(setOf("Circe"))
        val back = model(model.left())
        assertEquals(listOf("e", "“e”, Read: 2 of 5 books", setOf("Circe")), listOf(back.words.value, back.now.note, back.now.picked))
        assertEquals(listOf(null, null), model().let { listOf(it.words.value, it.now.picked) })
    }

    // A shelf of your own

    private fun shelves() {
        service.mine = listOf(MyShelf("s1", "Cozy", "For rain", listOf("Emma", "Dune", "Circe", "Gone")), MyShelf("s2", "Loaned", null, listOf("Dune")), MyShelf("s3", "Empty"))
    }

    private suspend fun open(id: String, left: String? = null) = model(left).apply {
        openShelf(id)
        until { now.shelf?.id == id }
    }

    @Test fun `your shelves, each with how many books of yours are on it`() = runBlocking {
        shelves()
        val model = model()
        until { model.now.shelves.isNotEmpty() }
        assertEquals(listOf("Cozy" to 3, "Loaned" to 1, "Empty" to 0), model.now.shelves.map { it.name to it.books })
        assertNull(model.now.shelf)
        shelf.gone("Emma")
        until { model.now.shelves[0].books == 2 }
    }

    @Test fun `one that's open shows its books in your order, and can't be folded`() = runBlocking {
        shelves()
        val model = open("s1")
        assertEquals(listOf("Emma", "Dune", "Circe"), model.now.sections.single().books.map { it.row.id })
        assertEquals(OpenShelf("s1", "Cozy", "For rain", ShelfOrder.Mine, ShelfAudience.Library), model.now.shelf)
        assertEquals(listOf(3, 3), listOf(model.now.total, model.now.shown))
        assertFalse(model.now.folds || model.now.narrowed)
        assertNull(model.now.offer)
        model.search("dune")
        assertEquals("“dune”: 1 of 3 books", model.now.note)
        model.clear()
        model.status("reading")
        assertEquals("Reading now: 0 of 3 books", model.now.note)
        assertEquals("clearing the filter stays on the shelf", "s1", model.apply { clear() }.now.shelf?.id)
        model.openShelf(null)
        assertEquals(5, model.now.shown)
    }

    @Test fun `one order for all your shelves, also the next time, and it leaves the rest as it was`() = runBlocking {
        shelves()
        val model = open("s1")
        model.sortShelf(ShelfOrder.Title)
        assertEquals(listOf("Circe", "Dune", "Emma"), model.now.sections.single().books.map { it.row.id })
        assertEquals(LibraryArrangement(), model.now.arrangement)
        until { File(folder.root, "copies/$ME").list().orEmpty().any { "view" in it } }
        delay(50)
        assertEquals(ShelfOrder.Title, open("s2").now.shelf?.order)
    }

    @Test fun `the open one comes back after Android closed the app, and not after you did`() = runBlocking {
        shelves()
        val left = open("s1").left()
        val back = model(left)
        until { back.now.shelf?.id == "s1" }
        assertNull(model().now.shelf)
    }

    @Test fun `when the open one isn't there anymore it's your whole Library again`() = runBlocking {
        shelves()
        val model = open("s2")
        mine.remove(mine.all.value!!.single { it.id == "s2" }.id)
        until { model.now.shelf == null && model.now.shown == 5 }
        assertNull("and it isn't remembered", model(model.left()).now.shelf)
    }

    @Test fun `a tag from a book's page leaves the shelf`() = runBlocking {
        shelves()
        val model = open("s2")
        model.openTag("beach")
        assertNull(model.now.shelf)
        assertEquals("beach: 2 of 5 books", model.now.note)
    }

    @Test fun `all of them on their shelves, a book on two of them twice`() = runBlocking {
        shelves()
        val model = model()
        until { model.now.shelves.isNotEmpty() }
        model.group(GroupBy.Shelves)
        assertEquals(mapOf("Reading now" to listOf("Piranesi"), "Cozy" to listOf("Emma", "Dune", "Circe"), "Loaned" to listOf("Dune"), "Want to read" to listOf("Maus")), model.standing())
    }

    // Picking several

    @Test fun `picks books, all that show, and none`() = runBlocking {
        val model = model()
        assertNull(model.now.picked)
        model.select()
        assertEquals(emptySet<String>(), model.now.picked)
        model.pick(setOf("Circe"))
        model.pick(setOf("Dune"))
        model.pick(setOf("Circe"))
        assertEquals(setOf("Dune"), model.now.picked)
        model.status("finished")
        assertEquals("only what shows can be changed", emptySet<String>(), model.now.picked)
        model.pickAll()
        assertEquals(setOf("Circe", "Emma"), model.now.picked)
        shelf.gone("Emma")
        assertEquals("a book that left your library is no pick", setOf("Circe"), model.now.picked)
        assertTrue(model.now.allPicked)
        model.pickAll()
        assertEquals(emptySet<String>(), model.now.picked)
        model.done()
        assertNull(model.now.picked)
    }

    @Test fun `books in a folded shelf aren't picked with the rest`() = runBlocking {
        val model = model()
        model.fold("finished")
        model.select()
        assertFalse("while picking every shelf is open", model.now.sections.any { it.folded })
        model.pickAll()
        assertEquals(5, model.now.picked?.size)
        model.done()
        assertTrue(model.now.sections.single { it.key == "finished" }.folded)
    }

    // Series

    @Test fun `the books of your series that you don't have, asked for once`() = runBlocking {
        service.books = listOf(inSeries("The Way of Kings", "finished", 1.0), inSeries("Words of Radiance", "reading", 2.0), inSeries("Edgedancer", "finished", 2.5), row("Emma", "finished"))
        val catalog = listOf(MissingBook("book-The Way of Kings", "The Way of Kings, Part One", null, 1.5), MissingBook("oath", "Oathbringer", null, 3.0))
        service.inSeries = mapOf("997" to (Series.key("The Stormlight Archive") to catalog))
        val model = model()
        model.findMissing()
        assertTrue("only when it's grouped by series", service.asked.none { "booksOfSeries" in it })
        model.arrange(LibraryArrangement(GroupBy.Series))
        model.findMissing()
        model.findMissing()
        assertEquals(1, service.asked.count { it == "booksOfSeries 997" })
        val series = model.now.sections.single { it.key.startsWith("series-") }
        assertEquals("2 of 10 read · Reading Words of Radiance", series.summary)
        assertEquals(listOf("#1", "#2.5"), series.books.map { it.place })
        assertEquals("the one you have in another edition is not missing", listOf("Oathbringer"), series.missing.map { it.title })
        assertNull(model.now.sections.single { it.key == "standalone" }.books.single().place)
        model.search("way")
        assertEquals("no places to fill in a search", 0, model.now.sections.sumOf { it.missing.size })
        model.closeSearch()
        shelf.refresh()
        model.findMissing()
        assertEquals("your books came again", 2, service.asked.count { it == "booksOfSeries 997" })
    }

    @Test fun `without the catalog the series still stand, and it's asked again next time`() = runBlocking {
        service.books = listOf(inSeries("The Way of Kings", "finished", 1.0))
        service.before = { if ("booksOfSeries" in it) throw BackendError(null, "", "") }
        val model = model()
        model.arrange(LibraryArrangement(GroupBy.Series))
        model.findMissing()
        assertEquals("1 of 10 read", model.now.sections.single().summary)
        model.findMissing()
        assertEquals(2, service.asked.count { "booksOfSeries" in it })
    }

    // Genres

    private fun unknown(count: Int) = (1..count).map { row("Book $it", "finished") }

    @Test fun `genres are found a few at a time while it's grouped by them`() = runBlocking {
        service.books = unknown(20)
        service.genreFills += listOf(GenreFill(8, 12), GenreFill(8, 4), GenreFill(4, 0))
        val answers = CompletableDeferred<Unit>()
        val model = model()
        model.findGenres()
        assertTrue(service.asked.none { it == "findGenres" })
        model.arrange(LibraryArrangement(GroupBy.Genre))
        service.before = { if (it == "findGenres") answers.await() }
        model.findGenres()
        assertEquals(20, model.now.findingGenres)
        model.findGenres()
        answers.complete(Unit)
        until { model.now.findingGenres == null }
        assertEquals("turns until none are left, and one search at a time", 3, service.asked.count { it == "findGenres" })
        assertEquals("your books come again after each turn", 4, service.asked.count { it == "library" })
    }

    @Test fun `it stops looking when the catalog doesn't answer`() = runBlocking {
        service.books = unknown(20)
        val model = model()
        model.arrange(LibraryArrangement(GroupBy.Genre))
        service.genreFills += GenreFill(0, 20)
        model.findGenres()
        until { model.now.findingGenres == null }
        assertEquals(1, service.asked.count { it == "findGenres" })
        service.before = { if (it == "findGenres") throw BackendError(500, "", "") }
        model.findGenres()
        until { service.asked.count { it == "findGenres" } == 2 && model.now.findingGenres == null }
    }

    @Test fun `sixty turns at most`() = runBlocking {
        service.books = unknown(2)
        repeat(70) { service.genreFills += GenreFill(1, 99) }
        val model = model()
        model.arrange(LibraryArrangement(GroupBy.Genre))
        model.findGenres()
        until { model.now.findingGenres == null }
        assertEquals(60, service.asked.count { it == "findGenres" })
    }

    @Test fun `a tag from a book's page opens your whole library on it`() = runBlocking {
        val model = model()
        model.search("piranesi")
        model.kind(BookKind.Comics)
        model.select()
        model.openTag("beach")
        assertEquals(listOf(null, "beach: 2 of 5 books", null), listOf(model.words.value, model.now.note, model.now.picked))
    }

    @Test fun `an empty library has nothing to show`() = runBlocking {
        service.books = emptyList()
        shelf.load()
        val model = main.kept(LibraryModel(service, shelf, tags, mine.all, MutableStateFlow(null), copies, ME, EmptyCoroutineContext))
        until { model.view.value != null }
        assertEquals(0 to emptyList<SectionView>(), model.now.total to model.now.sections)
    }
}
