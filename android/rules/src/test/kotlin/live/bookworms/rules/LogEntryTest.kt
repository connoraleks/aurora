package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LogEntryTest {
    @Serializable
    data class Question(val mode: String, val position: String, val total: String?)

    @Serializable
    data class Place(val percent: Double, val page: Int?, val positionSeconds: Int?, val totalPages: Int?, val totalSeconds: Int?)

    private fun ready(input: LogInput): LoggedPlace = when (val result = LogEntry.read(input)) {
        is LogResult.Ready -> result.place
        is LogResult.Problem -> throw AssertionError("$input: ${result.words}")
    }

    private fun problem(input: LogInput): String? = (LogEntry.read(input) as? LogResult.Problem)?.words

    @Test
    fun `reads what was typed like the website`() = replay<Question, Place?>("log-entry") { q ->
        val total = q.total.orEmpty()
        val input = when (q.mode) {
            "percent" -> LogInput(LogMode.Percent, Format.Ebook, percent = q.position)
            "page" -> LogInput(LogMode.Page, Format.Physical, page = q.position, pages = total)
            "time" -> LogInput(LogMode.Listened, Format.Audiobook, time = q.position, length = total)
            "left" -> LogInput(LogMode.TimeLeft, Format.Audiobook, time = q.position, length = total)
            else -> error(q.mode)
        }
        (LogEntry.read(input) as? LogResult.Ready)?.place?.let { Place(it.percent, it.page, it.positionSeconds, it.totalPages, it.totalSeconds) }
    }

    @Test
    fun `offers each format's own ways, and chapters always`() {
        assertEquals(listOf(LogMode.Page, LogMode.Percent, LogMode.Chapter), LogEntry.modes(Format.Physical))
        assertEquals(listOf(LogMode.Percent, LogMode.Page, LogMode.Chapter), LogEntry.modes(Format.Ebook))
        assertEquals(listOf(LogMode.Percent, LogMode.Page, LogMode.Chapter), LogEntry.modes(null))
        assertEquals(listOf(LogMode.TimeLeft, LogMode.Listened, LogMode.Percent, LogMode.Chapter), LogEntry.modes(Format.Audiobook))
        for (format in Format.entries + null) assertEquals(LogEntry.modes(format).first(), LogEntry.defaultMode(format))
        assertEquals(listOf(LogMode.Percent, LogMode.Percent, LogMode.TimeLeft), listOf(Format.Physical, Format.Ebook, Format.Audiobook).map { LogEntry.defaultMode(it, ProgressUnit.Percent) })
    }

    @Test
    fun `knows a format by the database's word`() {
        assertEquals(Format.Audiobook, Format.of("audiobook"))
        assertNull(Format.of(null))
        assertNull(Format.of("vinyl"))
    }

    // A ten-hour audiobook with credits, as in ChaptersTests on the iPhone.
    private val chapters = Chapters.merge(
        text = listOf(TextChapter("Prologue", 0.0), TextChapter("Chapter 1", 5.0), TextChapter("Chapter 2", 40.0), TextChapter("Chapter 3", 80.0)),
        audio = listOf(
            AudioChapter("Opening Credits", 0.0), AudioChapter("Prologue", 120.0), AudioChapter("Chapter 1", 2000.0),
            AudioChapter("Chapter 2", 14000.0), AudioChapter("Chapter 3", 30000.0), AudioChapter("End Credits", 35900.0),
        ),
        audioSeconds = 36000.0,
    )

    private fun listening(mode: LogMode) = LogInput(mode, Format.Audiobook, chapters = chapters, audioSeconds = 36000)

    @Test
    fun `places a time through the chapters`() {
        val place = ready(listening(LogMode.Listened).copy(time = "6h 6m", length = "10:00"))
        assertEquals(LoggedPlace(59.9, positionSeconds = 21960, totalSeconds = 36000, chapter = "Chapter 2"), place)
        assertEquals(place, ready(listening(LogMode.TimeLeft).copy(time = "3:54", length = "10:00")))
    }

    @Test
    fun `goes by the share of the time in another recording`() {
        assertEquals(50.0, ready(listening(LogMode.Listened).copy(time = "6:00", length = "12:00")).percent, 0.0)
        // No recording known: nothing to place it with.
        assertEquals(50.0, ready(listening(LogMode.Listened).copy(time = "5:00", length = "10:00", audioSeconds = null)).percent, 0.0)
    }

    @Test
    fun `logs a chapter, and how far into it`() {
        val start = listening(LogMode.Chapter).copy(chapterIndex = 2)
        assertEquals(LoggedPlace(40.0, positionSeconds = 14000, totalSeconds = 36000, chapter = "Chapter 2"), ready(start))
        val into = ready(start.copy(chapterTime = "2:13:20"))
        assertEquals(LoggedPlace(60.0, positionSeconds = 22000, totalSeconds = 36000, chapter = "Chapter 2"), into)
        assertEquals(into, ready(start.copy(chapterTime = "2:13:20", chapterTimeIsLeft = true)))
        // On paper the time isn't asked for, so what's left in the field doesn't count.
        assertEquals(LoggedPlace(40.0, chapter = "Chapter 2"), ready(start.copy(format = Format.Physical, chapterTime = "2:13:20")))
    }

    @Test
    fun `takes the length typed for a chapter it has no times for`() {
        val untimed = Chapters.merge(listOf(TextChapter("1", 0.0), TextChapter("2", 50.0)), emptyList(), null)
        val input = LogInput(LogMode.Chapter, Format.Audiobook, chapters = untimed, chapterIndex = 1, chapterTime = "10:00")
        assertEquals(LoggedPlace(75.0, chapter = "Chapter 2"), ready(input.copy(chapterLength = "20:00")))
        assertEquals(LoggedPlace(75.0, chapter = "Chapter 2"), ready(input.copy(chapterLength = "20m")))
        assertEquals(LoggedPlace(50.0, chapter = "Chapter 2"), ready(input))
    }

    @Test
    fun `names the chapter a percent or page falls in`() {
        assertEquals("Chapter 1", ready(LogInput(LogMode.Percent, Format.Ebook, percent = "39", chapters = chapters)).chapter)
        assertEquals("Chapter 2", ready(LogInput(LogMode.Page, Format.Physical, page = "120", pages = "300", chapters = chapters)).chapter)
    }

    @Test
    fun `says what's missing, first things first`() {
        val page = LogInput(LogMode.Page, null)
        assertEquals("Enter the page you're on.", problem(page))
        assertEquals("Enter how many pages your copy has.", problem(page.copy(page = "12")))
        assertEquals("Enter how many pages your copy has.", problem(page.copy(page = "12", pages = "0")))
        assertEquals("That page is past the end of the book.", problem(page.copy(page = "12", pages = "11")))
        for (mode in listOf(LogMode.TimeLeft, LogMode.Listened)) {
            val time = LogInput(mode, Format.Audiobook)
            assertEquals("Enter the time, like 6:12 or 6h 12m.", problem(time))
            assertEquals("Enter the audiobook's length, like 10:05.", problem(time.copy(time = "1:00")))
            assertEquals("Enter the audiobook's length, like 10:05.", problem(time.copy(time = "1:00", length = "0:00")))
            assertEquals("That's more than the whole audiobook.", problem(time.copy(time = "1:00", length = "0:59")))
        }
        assertEquals("Pick a chapter.", problem(LogInput(LogMode.Chapter, null)))
        assertEquals("Enter the chapter time like 14:03.", problem(listening(LogMode.Chapter).copy(chapterIndex = 1, chapterTime = "14")))
        assertEquals("Enter a percent from 0 to 100.", problem(LogInput(LogMode.Percent, null)))
    }

    @Test
    fun `reads any keyboard's digits and decimals`() {
        assertEquals(4.5, ready(LogInput(LogMode.Percent, Format.Ebook, percent = "4,5")).percent, 0.0)
        assertEquals(42.5, ready(LogInput(LogMode.Percent, Format.Ebook, percent = "٤٢٫٥٪")).percent, 0.0)
        val page = ready(LogInput(LogMode.Page, Format.Physical, page = "١٢٠", pages = "٣٠٠"))
        assertEquals(LoggedPlace(40.0, page = 120, totalPages = 300), page)
        assertEquals("Enter the page you're on.", problem(LogInput(LogMode.Page, Format.Physical, page = "99999999999999", pages = "300")))
    }

    @Test
    fun `counts pages on from where you were, and stops at the end`() {
        assertEquals(126, LogEntry.fromPage(percent = 42.0, typedPages = "300", knownPages = 280))
        assertEquals(118, LogEntry.fromPage(percent = 42.0, typedPages = "", knownPages = 280))
        assertNull(LogEntry.fromPage(percent = 0.0, typedPages = "300", knownPages = null))
        assertNull(LogEntry.fromPage(percent = 42.0, typedPages = "", knownPages = null))
        assertEquals("136", LogEntry.addPages(10, page = "", from = 126, pages = "300"))
        assertEquals("25", LogEntry.addPages(25, page = "", from = null, pages = ""))
        assertEquals("62", LogEntry.addPages(50, page = "12", from = 126, pages = "300"))
        assertEquals("300", LogEntry.addPages(50, page = "290", from = 126, pages = "300"))
        assertEquals("2147483647", LogEntry.addPages(50, page = "2147483640", from = null, pages = ""))
    }

    @Test
    fun `reads the minutes, which can be left out`() {
        assertEquals(MinutesRead.Minutes(null), LogEntry.minutesRead("  "))
        assertEquals(MinutesRead.Minutes(25), LogEntry.minutesRead(" 25 "))
        assertEquals(MinutesRead.Minutes(1440), LogEntry.minutesRead("1440"))
        for (text in listOf("0", "1441", "-5", "an hour", "2.5")) {
            assertEquals(text, MinutesRead.Problem("Enter the time read in minutes, like 25."), LogEntry.minutesRead(text))
        }
    }

    @Test
    fun `says what will be saved`() {
        assertEquals("Saves as 42% · Chapter 2", LogEntry.summary(LoggedPlace(42.9, chapter = "Chapter 2")))
        assertEquals("Saves as 42%", LogEntry.summary(LoggedPlace(42.0)))
    }
}
