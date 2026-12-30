package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class StacksTest {
    @Serializable
    data class Own(val id: String, val name: String, val entryIds: List<String>)

    @Serializable
    data class Question(val arrangement: String, val without: List<String>)

    @Serializable
    data class Item(val book: String? = null, val stack: String? = null, val series: String? = null, val name: String? = null, val books: List<String>? = null)

    @Serializable
    data class Away(val stack: String?, val series: String?, val name: String, val count: Int, val home: String)

    @Serializable
    data class Shelf(val key: String, val items: List<Item>, val elsewhere: List<Away>)

    private val library = known<List<KnownCopy>>("library-books").getValue("stacks").map { it.book() }
    private fun book(id: String) = library.first { it.id == id }

    /** As the website's cases name them. "gone" has none. */
    private val names = mapOf("dune" to "Dune, again", "years" to "Comfort reads", "alone" to "By itself", "wishes" to "Wishes")
    private val shelves = listOf(OwnShelf("s1", "Lent out", listOf("emma", "persuasion", "dune", "messiah", "elan")))

    @Test fun `stacks stand where the website puts them`() = replay<Question, List<Shelf>>("stack-layouts") { q ->
        val by = LibraryArrangement.parse(q.arrangement)
        val books = library.filter { it.id !in q.without }
        val sections = Arrangement.sections(books, by, shelves = shelves)
        val laid = Stacks.layout(sections, books, names, by.normalized.stackSeries)
        assertEquals(sections.size, laid.size)
        fun own(stack: StackRef) = (stack as? StackRef.Own)?.id
        fun series(stack: StackRef) = (stack as? StackRef.OfSeries)?.key
        sections.zip(laid) { section, shelf ->
            Shelf(
                section.key,
                shelf.on.map { on -> if (on is OnShelf.Stack) Item(stack = own(on.ref), series = series(on.ref), name = on.name, books = on.ids) else Item(book = (on as OnShelf.Book).id) },
                shelf.elsewhere.map { Away(own(it.ref), series(it.ref), it.name, it.count, it.home) },
            )
        }
    }

    @Serializable
    data class Told(val order: List<String>, val years: String?, val name: String, val series: String?)

    @Test fun `a stack's order, years and name`() = replay<List<String>, Told>("stack-books") { ids ->
        val books = ids.map(::book)
        Told(Stacks.order(books).map { it.id }, Stacks.years(books), Stacks.name(books), Stacks.sharedSeries(books))
    }

    @Test fun `the years it was read over`() = replay<List<String?>, String?>("stack-years") { days -> Stacks.years(days.mapIndexed { i, day -> ShelfBook("$i", "finished", "", day) }) }

    @Serializable
    data class Line(val count: Int, val alone: Boolean, val home: String?, val kind: String?)

    @Test fun `what leads to a stack on another shelf`() = replay<Line, String>("stack-elsewhere") { q ->
        Stacks.elsewhere("Dune", q.count, q.alone, q.home, BookKind.entries.find { it.key == q.kind })
    }

    @Serializable
    data class Fanned(val scale: Double, val shift: Double, val tilt: Double)

    @Test fun `how its covers fan out`() = replay<Int, Fanned>("stack-fans") { back -> Stacks.fan(back).run { Fanned(scale, shift, tilt) } }
}
