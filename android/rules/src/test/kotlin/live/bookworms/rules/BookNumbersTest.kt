package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class BookNumbersTest {
    // The answer says more about a book than the apps draw.
    private val json = Json { ignoreUnknownKeys = true }
    private val answers = cases("numbers-answer").map { json.decodeFromJsonElement<ReaderNumbers>(it.second) }
    private val all = answers[0]
    private val year = answers[1]

    @Serializable
    private data class Scope(val param: String, val label: String)

    @Serializable
    private data class Asked(val chart: String, val key: String, val order: String)

    @Serializable
    private data class Behind(val heading: String, val books: List<String>)

    @Test
    fun `a year or all time`() = replay<NumbersScope, Scope>("numbers-scope") { Scope(it.param, it.label) }

    @Test
    fun `the books behind a number, in each order`() = replay<Asked, Behind?>("numbers-books") { asked ->
        val chart = NumbersChart.entries.first { it.name.lowercase() == asked.chart }
        val order = NumbersOrder.entries.first { it.name.lowercase() == asked.order }
        all.numbers.group(chart, asked.key)?.let { Behind(it.heading, all.books(it, order).map(NumbersBook::id)) }
    }

    @Test
    fun `an answer is read whole`() {
        assertEquals("All time", all.numbers.scope.label)
        assertEquals(10, all.numbers.ratings.bars.size)
        assertNull(all.numbers.authors.fresh)
        assertNotNull(year.numbers.authors.fresh)
        assertEquals(year.numbers.scope.year, year.numbers.years.first())
        assertEquals(all.numbers.all.books, all.teaser?.books)
        assertEquals(all.numbers.library.keys, all.orders.title.toSet())
        assertEquals("Two Hands", all.numbers.library.getValue("00000000-0000-4000-8000-000000009040").title)
        assertEquals(listOf("Mara Ellison", "Theo Vance"), all.numbers.library.getValue("00000000-0000-4000-8000-000000009040").authors)
    }

    @Test
    fun `half stars are kept as the ten they're rated in`() {
        assertEquals(1, all.numbers.library.getValue("00000000-0000-4000-8000-000000009040").stars)
        assertNull(all.books(all.numbers.ratings.unrated, NumbersOrder.RATING).first().stars)
    }

    @Test
    fun `a book the answer doesn't have is left out, and one without a place goes last`() {
        val group = all.numbers.all.copy(ids = listOf("gone") + all.numbers.all.ids.take(2))
        assertEquals(all.numbers.all.ids.take(2), all.books(group, NumbersOrder.RATING).map { it.id })
        val short = all.copy(orders = all.orders.copy(title = all.orders.title - group.ids[1]))
        assertEquals(listOf(group.ids[2], group.ids[1]), short.books(group, NumbersOrder.TITLE).map { it.id })
    }
}
