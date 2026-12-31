package live.bookworms.rules

import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What you write on your page and the books you put there. */
class PageWordsTest {
    private val noon = Instant.parse("2026-12-31T12:00:00Z")

    @Test fun `a status as it's kept`() = replay<String, String>("clean-status", StatusLine::clean)

    @Test fun `until when it shows`() = replay<String?, String>("status-until") { StatusLine.until(it, noon, ZoneOffset.UTC) }

    @Test fun `that's a day of your own time zone`() = assertEquals("Shows until Jan 8", StatusLine.until(null, noon, ZoneId.of("Pacific/Kiritimati")))

    @Test fun `after a week it doesn't, unless it's pinned`() {
        assertEquals("It stopped showing on Dec 30. Change it, or pin it to show it again.", StatusLine.stopped("2026-12-23T11:59:59.9+00:00", noon, ZoneOffset.UTC))
        assertEquals(null, StatusLine.stopped("2026-12-24T12:00:01Z", noon, ZoneOffset.UTC))
        assertEquals("a time nobody can read", null, StatusLine.stopped("nonsense", noon, ZoneOffset.UTC))
        assertEquals(null, StatusLine.stopped(null, noon, ZoneOffset.UTC))
    }

    private fun book(id: String, title: String = id, author: String? = null) = SpaceBook(id, title, listOfNotNull(author))

    @Test fun `a book is never in the Top 8 twice, and there's no ninth`() {
        val seven = (1..7).map { book("$it") }
        assertEquals(seven, TopBooks.adding(seven, book("3")))
        val eight = TopBooks.adding(seven, book("8"))
        assertEquals(seven + book("8"), eight)
        assertEquals(eight, TopBooks.adding(eight, book("9")))
    }

    @Test fun `a book that's found is one you have by its title and first author`() {
        val dune = SpaceBook("d", "Dune", listOf("Frank Herbert", "Someone"))
        assertTrue(TopBooks.same(dune, "DUNE", listOf("frank herbert")))
        assertFalse(TopBooks.same(dune, "Dune", listOf("Brian Herbert")))
        assertFalse(TopBooks.same(dune, "Dune", emptyList()))
        assertTrue(TopBooks.same(book("b", "Beowulf"), "Beowulf", emptyList()))
    }
}
