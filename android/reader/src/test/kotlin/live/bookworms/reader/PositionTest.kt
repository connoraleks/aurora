package live.bookworms.reader

import live.bookworms.reader.place.BookProgress
import live.bookworms.reader.place.Position
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PositionTest {
    @Test fun percentThereAndBack() {
        val book = BookProgress(listOf(100, 300, 600))
        assertEquals(1000, book.total)
        assertEquals(25.0, book.percent(Position(1, 150)), 0.0)
        assertEquals(100.0, book.percent(Position(2, 600)), 0.0)
        assertEquals(99.9, book.percent(Position(2, 599)), 0.0)
        assertEquals(Position(2, 220), book.position(62.0))
        assertEquals(Position(0, 0), book.position(0.0))
        assertEquals(Position(2, 600), book.position(100.0))
        assertEquals(99.99, BookProgress(listOf(1_000_000)).percent(Position(0, 999_999)), 0.0)
    }

    @Test fun placesOutsideTheBook() {
        val book = BookProgress(listOf(100, 300))
        assertEquals(0.0, book.percent(Position(-1, 50)), 0.0)
        assertEquals(100.0, book.percent(Position(7, 0)), 0.0)
        assertEquals(25.0, book.percent(Position(0, 5000)), 0.0)
        assertEquals(0.0, BookProgress(emptyList()).percent(Position(0, 0)), 0.0)
        assertEquals(Position(0, 0), BookProgress(listOf(0, 0)).position(50.0))
    }

    @Test fun emptyChaptersAreSkipped() {
        val book = BookProgress(listOf(0, 100, 0, 100))
        assertEquals(Position(3, 0), book.position(50.0))
        assertEquals(Position(1, 20), book.position(10.0))
    }

    @Test fun savedTheIPhonesWay() {
        val page = "<html><body><p>a</p></body></html>"
        val book = FixtureBook.minimal("OEBPS/text/ch1.xhtml" to page, "OEBPS/text/ch2.xhtml" to page).open()
        val place = Position(1, 42, "OEBPS/text/ch2.xhtml")
        assertEquals("""{"href":"OEBPS/text/ch2.xhtml","index":1,"offset":42,"v":2}""", place.encoded())
        assertEquals(place, Position.decode(place.encoded(), book))
        // A file that moved within the book is found by its name.
        assertEquals(place, Position.decode("""{"href":"OEBPS/text/ch2.xhtml","index":0,"offset":42,"v":2}""", book))
        assertEquals(place, Position.decode("""{"index":1,"offset":42,"v":2}""", book))
        for (no in listOf("", "{", "[]", """{"index":1,"offset":42}""", """{"index":9,"offset":42,"v":2}""", """{"index":"1","offset":42,"v":2}""", """{"href":"x"}""")) {
            assertNull(no, Position.decode(no, book))
        }
    }
}
