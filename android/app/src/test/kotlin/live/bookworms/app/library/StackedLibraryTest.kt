package live.bookworms.app.library

import java.io.File
import kotlin.coroutines.EmptyCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.BookKind
import live.bookworms.rules.GroupBy
import live.bookworms.rules.LibraryArrangement
import live.bookworms.rules.StackRef
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Your stacks, and those that series make, among the Library's shelves. */
class StackedLibraryTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private fun dune(number: Int, year: Int, stack: String? = "t1") = row("Dune $number", "finished", 100.0, finished = "$year-05-01", id = "d$number").run {
        copy(stackId = stack, book = book.copy(seriesName = "Dune", seriesPosition = number.toDouble()))
    }

    private val service = FakeBackend().apply {
        books = listOf(dune(1, 2024), dune(2, 2025), dune(3, 2026), row("Emma", "finished", 100.0, finished = "2026-02-01"), row("Circe", "want_to_read"), row("Maus", "want_to_read").run { copy(book = book.copy(comicKind = "graphic_novel")) })
        mine = listOf(MyShelf("s1", "Cozy", null, listOf("d1", "d2")))
    }
    private val names = MutableStateFlow<Map<String, String>?>(mapOf("t1" to "Sand"))
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME) { 0 }) }

    private suspend fun until(what: () -> Boolean) = withTimeout(5_000) { while (!what()) delay(5) }

    private suspend fun model(): LibraryModel {
        shelf.load()
        val mine = main.kept(MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, Notes())).apply { load() }
        val model = main.kept(LibraryModel(service, shelf, main.kept(TagStore(service, copies, ME)), mine.all, names, copies, ME, EmptyCoroutineContext))
        until { model.view.value?.shelves?.size == 1 }
        return model
    }

    private val LibraryModel.now get() = view.value!!

    /** What stands on each shelf: a book by its id, a stack by its name and how many it has. */
    private fun LibraryModel.standing() = now.sections.associate { section ->
        section.title to section.on.map {
            when (it) {
                is Placed.One -> it.standing.row.id
                is Placed.Stacked -> it.stack.run { "$name: ${ids.joinToString()}" }
            }
        }
    }

    @Test fun `a stack stands once, and the shelf still counts its books`() = runBlocking {
        val model = model()
        assertEquals(mapOf("Read" to listOf("Sand: d1, d2, d3", "Emma"), "Want to read" to listOf("Circe", "Maus")), model.standing())
        assertEquals("4 books", model.now.sections[0].count)
        assertEquals(4, model.now.sections[0].books.size)
        val stack = (model.now.sections[0].on[0] as Placed.Stacked).stack
        assertEquals(StackRef.Own("t1") to "3 books, read 2024–26", stack.ref to stack.says)
        assertEquals(6, model.now.shown)
        names.value = mapOf("t1" to "Arrakis")
        assertEquals("Arrakis: d1, d2, d3", model.standing()["Read"]!![0])
        names.value = emptyMap()
        assertEquals("one without a name isn't there", 4, model.standing()["Read"]!!.size)
    }

    @Test fun `across the years it stands with the latest, and the others say where`() = runBlocking {
        val model = model()
        model.group(GroupBy.Year)
        assertEquals(mapOf("Read in 2026" to listOf("Sand: d1, d2, d3", "Emma"), "Read in 2025" to emptyList(), "Read in 2024" to emptyList(), "Want to read" to listOf("Circe", "Maus")), model.standing())
        assertEquals(
            listOf(emptyList(), listOf("1 book in your “Sand” stack, under Read in 2026"), listOf("1 book in your “Sand” stack, under Read in 2026"), emptyList()),
            model.now.sections.map { section -> section.elsewhere.map { it.words } },
        )
        assertEquals(StackRef.Own("t1"), model.now.sections[1].elsewhere.single().ref)
    }

    @Test fun `a search, a filter and a shelf of your own show every book by itself`() = runBlocking {
        val model = model()
        model.search("dune")
        assertEquals(mapOf("Read" to listOf("d3", "d2", "d1")), model.standing())
        model.closeSearch()
        model.status("finished")
        assertEquals(4, model.standing()["Read"]!!.size)
        model.clear()
        model.kind(BookKind.Books)
        assertEquals(4, model.standing()["Read"]!!.size)
        model.clear()
        model.openShelf("s1")
        assertEquals(listOf("d1", "d2"), model.standing().values.single().sorted())
    }

    @Test fun `every series stacks when you say so, also among books or comics, and that's kept`() = runBlocking {
        val model = model()
        assertFalse(model.now.arrangement.stackSeries)
        model.stackSeries(true)
        assertEquals("the series takes over your own stack of just its books", listOf("Dune: d1, d2, d3", "Emma"), model.standing()["Read"])
        assertEquals(StackRef.OfSeries("dune"), (model.now.sections[0].on[0] as Placed.Stacked).stack.ref)
        model.kind(BookKind.Books)
        assertEquals(listOf("Dune: d1, d2, d3", "Emma"), model.standing()["Read"])
        model.search("dune")
        assertEquals(listOf("d3", "d2", "d1"), model.standing()["Read"])
        model.clear()
        model.group(GroupBy.Author)
        assertTrue("another grouping keeps it", model.now.arrangement.stackSeries)
        assertEquals(LibraryArrangement(GroupBy.Author, model.now.arrangement.order, true).text, model.now.arrangement.text)
    }

    @Test fun `a stack is picked whole, and all of them count its books`() = runBlocking {
        val model = model()
        model.select()
        model.pick(setOf("d2"))
        assertEquals(setOf("d2"), model.now.picked)
        model.pick(setOf("d1", "d2", "d3"))
        assertEquals(setOf("d1", "d2", "d3"), model.now.picked)
        model.pick(setOf("d1", "d2", "d3"))
        assertEquals(emptySet<String>(), model.now.picked)
        model.pickAll()
        assertEquals(6, model.now.picked?.size)
        assertTrue(model.now.allPicked)
    }

    @Test fun `a stack left with one book on this shelf is that book`() = runBlocking {
        val model = model()
        shelf.changed(setOf("d2", "d3")) { it.on("want_to_read") }
        until { model.now.sections[0].books.size == 2 }
        assertEquals(setOf("d1", "Emma"), model.standing()["Read"]!!.toSet())
    }
}
