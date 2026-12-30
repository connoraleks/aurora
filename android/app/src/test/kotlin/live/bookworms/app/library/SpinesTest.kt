package live.bookworms.app.library

import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import java.io.File
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.math.floor
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.MainNow
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.MyShelf
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.GroupBy
import live.bookworms.rules.MissingBook
import live.bookworms.rules.Series
import live.bookworms.rules.SpineStyle
import live.bookworms.rules.Spines
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Your books standing spine-out: which do, and how each one looks. */
class SpinesTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private fun ShelfRow.of(genre: String?, pages: Int? = null) = copy(ownGenre = genre, book = book.copy(pageCount = pages))
    private fun king(title: String, status: String, number: Int, genre: String?) =
        row(title, status, author = "Brandon Sanderson").run { copy(book = book.copy(seriesName = "The Stormlight Archive", seriesPosition = number.toDouble(), series = JsonPrimitive("997"))) }.of(genre)

    private val series = Series.key("The Stormlight Archive")
    private val service = FakeBackend().apply {
        books = listOf(
            row("Piranesi").of("fantasy"), king("The Way of Kings", "finished", 1, "fantasy"), king("Words of Radiance", "finished", 2, "fantasy"), king("Oathbringer", "want_to_read", 3, "science-fiction"),
            row("Dune", "want_to_read", author = "Frank Herbert").of("science-fiction", 688), row("Emma", "want_to_read", author = null).of(null).copy(totalPages = 1000),
        )
        inSeries = mapOf("997" to (series to listOf(MissingBook("rhythm", "Rhythm of War", null, 4.0))))
        mine = listOf(MyShelf("s1", "Best", null, listOf("Piranesi", "Dune")))
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val names = MutableStateFlow<Map<String, String>?>(null)

    private suspend fun until(what: () -> Boolean) = withTimeout(5_000) { while (!what()) delay(5) }

    private suspend fun model(layout: Layout = Layout.Spines): LibraryModel {
        val shelf = main.kept(ShelfModel(service, copies, ME) { 0 })
        val mine = main.kept(MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, Notes()))
        shelf.load()
        mine.load()
        val model = main.kept(LibraryModel(service, shelf, main.kept(TagStore(service, copies, ME)), mine.all, names, copies, ME, EmptyCoroutineContext))
        until { model.view.value != null }
        model.show(layout)
        return model
    }

    private val LibraryModel.now get() = view.value!!
    private fun LibraryModel.section(title: String) = now.sections.single { it.title == title }

    @Test fun `every book stands spine-out except those you're reading`() = runBlocking {
        val model = model()
        assertEquals(mapOf("Reading now" to emptySet(), "Read" to setOf("The Way of Kings", "Words of Radiance"), "Want to read" to setOf("Oathbringer", "Dune", "Emma")), model.now.sections.associate { it.title to it.spines.keys })
        assertEquals(listOf(Layout.Covers, Layout.Spines, Layout.Spines), model.now.sections.map { it.shownAs(model.now.layout) })
        assertEquals(Spines.layout("Dune", "Frank Herbert", 688, "science-fiction"), model.section("Want to read").spines["Dune"])
        assertEquals("your copy's own pages, and no author", Spines.layout("Emma", null, 1000, null), model.section("Want to read").spines["Emma"])
        model.show(Layout.Covers)
        assertTrue(model.now.sections.all { it.spines.isEmpty() && it.shownAs(model.now.layout) == Layout.Covers })
        model.show(Layout.List)
        assertEquals(Layout.List, model.section("Reading now").shownAs(model.now.layout))
    }

    @Test fun `on a shelf of your own also those you're reading`() = runBlocking {
        val model = model()
        model.openShelf("s1")
        assertEquals(setOf("Piranesi", "Dune"), model.now.sections.single().spines.keys)
        assertEquals(Layout.Spines, model.now.sections.single().shownAs(Layout.Spines))
    }

    @Test fun `a series is bound alike, as most of its books, whatever shows of it`() = runBlocking {
        val model = model()
        val spine = model.section("Want to read").spines.getValue("Oathbringer")
        assertEquals(SpineStyle.Engraved, spine.style)
        assertEquals(Spines.layout("Oathbringer", "Brandon Sanderson", Spines.pages(null, null), "fantasy", series), spine)
        model.search("oath")
        assertEquals(spine, model.now.sections.single().spines["Oathbringer"])
    }

    @Test fun `a book your series misses has a place of its size`() = runBlocking {
        val model = model()
        model.group(GroupBy.Series)
        model.findMissing()
        until { model.now.sections.any { it.missing.isNotEmpty() } }
        val shelf = model.now.sections.single { it.missing.isNotEmpty() }
        assertEquals(Spines.layout("Rhythm of War", null, Spines.pages(null, null), null, series), shelf.spines["rhythm"])
    }

    @Test fun `a stack's books stand in it as spines, also those read in other years`() = runBlocking {
        service.books = listOf("2024", "2025", "2026").map { row("Read $it", "finished", 100.0, finished = "$it-05-01").copy(stackId = "t1") }
        names.value = mapOf("t1" to "Sand")
        val model = model()
        model.group(GroupBy.Year)
        assertEquals(setOf("Read 2024", "Read 2025", "Read 2026"), model.section("Read in 2026").spines.keys)
        assertEquals("they stand in the stack", emptySet<String>(), model.section("Read in 2024").spines.keys)
    }

    @Test fun `a stack shows as many as fit on a row, and twelve at most`() = runBlocking {
        names.value = mapOf("t1" to "Sand")
        suspend fun pile(pages: Int): Piece.Pile {
            service.books = List(30) { row("Volume $it", "finished", 100.0).of(null, pages).copy(stackId = "t1") }
            return model().now.sections.single().spineRows(SpineRoom(371.dp, emptyMap(), Density(1f))).single().single() as Piece.Pile
        }
        val thick = pile(1000)
        assertTrue("${thick.spines.size} in ${thick.wide}", thick.spines.size in 5..11 && thick.wide <= 363.dp)
        assertEquals(12, pile(100).spines.size)
    }

    @Test fun `rows and stacks fit in the pixels the phone rounds them to`() = runBlocking {
        names.value = mapOf("t1" to "Sand")
        service.books = List(300) { i -> row("Volume $i", if (i < 30) "finished" else "want_to_read").of(null, 100 + 37 * i % 900).copy(stackId = "t1".takeIf { i < 30 }) }
        val now = model().now
        for (density in listOf(2.625f, 2.75f, 3.5f)) for (width in 320..430 step 5) with(Density(density)) {
            val room = SpineRoom(width.dp, emptyMap(), this)
            val across = floor(width * density).toInt() - 2 * 4.dp.roundToPx()
            for (row in now.sections.flatMap { it.spineRows(room) }) {
                val used = row.sumOf { it.wide.roundToPx() } + (row.size - 1) * 2.dp.roundToPx()
                assertTrue("$used of $across at $density", used <= across)
                for (pile in row.filterIsInstance<Piece.Pile>()) assertEquals(pile.spines.sumOf { (_, spine) -> (room.tall * spine.width.toFloat()).roundToPx() } + (pile.spines.size - 1) * 1.dp.roundToPx(), pile.wide.roundToPx())
            }
        }
    }
}
