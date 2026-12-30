package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class ReadingSpeedTest {
    @Serializable
    private data class Said(val pages: Int, val value: String, val detail: String, val label: String)

    @Serializable
    private data class Overall(val reading: BookSpeed? = null, val listening: BookSpeed? = null)

    @Serializable
    private data class Quick(val pages: Int, val days: Int)

    @Serializable
    private data class QuickSaid(val aDay: String, val detail: String)

    @Serializable
    private data class Course(val started: String? = null, val finish: String? = null, val today: String)

    @Test
    fun `a book's speed is said as on the website`() = replay<BookSpeed, Said>("speed-book") {
        Said(ReadingSpeed.pagesAnHour(it), ReadingSpeed.value(it), ReadingSpeed.detail(it), ReadingSpeed.label(it.listening, it.speed))
    }

    @Test
    fun `your speed over all your books`() = replay<List<BookSpeed>, Overall>("speed-overall") { rows ->
        ReadingSpeed.overall(rows).let { Overall(it.reading, it.listening) }
    }

    @Test
    fun `how quickly a book was read`() = replay<Quick, QuickSaid>("speed-quick") {
        val read = QuickRead(bookId = "b1", title = "Salt Road", pages = it.pages, days = it.days)
        QuickSaid(ReadingSpeed.aDay(read), ReadingSpeed.quick(read))
    }

    @Test
    fun `the day you're on and what you're on course for`() = replay<Course, String?>("speed-course") { ReadingSpeed.courseLine(it.started, it.finish, it.today) }

    @Test
    fun `no time at all is no speed, as on the iPhone`() {
        val none = BookSpeed("b1", "Salt Road", listening = false, pages = 40.0, seconds = 0.0, estimated = false)
        assertEquals(0, ReadingSpeed.pagesAnHour(none))
        assertEquals("0", ReadingSpeed.value(none))
        assertEquals("1 a day", ReadingSpeed.aDay(QuickRead("b1", "Salt Road", pages = 0, days = 0)))
    }
}
