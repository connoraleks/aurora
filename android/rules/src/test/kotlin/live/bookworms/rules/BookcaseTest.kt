package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class BookcaseTest {
    @Serializable
    data class Book(val id: String, val status: String, val updatedAt: String, val finishedOn: String?)

    @Serializable
    data class Shelf(val key: String, val title: String, val ids: List<String>)

    @Test
    fun `cuts a library into the website's shelves`() = replay<List<Book>, List<Shelf>>("library") { books ->
        Bookcase.byStatus(books.map { ShelfBook(it.id, it.status, it.updatedAt, it.finishedOn) }).map { Shelf(it.key, it.title, it.ids) }
    }

    @Test
    fun `leaves out a book whose status this version doesn't know`() = assertEquals(
        listOf(ShelfSection("reading", "Reading now", listOf("a"))),
        Bookcase.byStatus(listOf(ShelfBook("b", "paused", "2026-12-28", null), ShelfBook("a", "reading", "2026-12-27", null))),
    )

    @Serializable
    data class Copy(val status: String, val percent: Double, val rating: Int?, val author: String?)

    @Serializable
    data class Second(val stars: Int?, val progress: String?, val text: String?)

    @Test
    fun `says under a book what the website says`() = replay<Copy, Second>("shelf-label") {
        when (val line = Bookcase.secondLine(it.status, it.percent, it.rating, it.author)) {
            is SecondLine.Stars -> Second(line.rating, null, null)
            is SecondLine.Progress -> Second(null, Percent.text(line.percent), null)
            is SecondLine.Text -> Second(null, null, line.text)
        }
    }
}
