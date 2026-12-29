package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DurationsTest {
    @Test
    fun `reads the whole book's time like the website`() = replay<String, Int?>("durations") { Durations.parse(it) }

    // ChaptersTests.testDurations on the iPhone.
    @Test
    fun `reads a time in a chapter as minutes and seconds`() {
        assertEquals(843, Durations.parseChapterClock("14:03"))
        assertEquals(3761, Durations.parseChapterClock("-1:02:41"))
        assertEquals(843, Durations.parseChapterClock(" 14:03 "))
        for (text in listOf("", "14", "14:60", "soon", "1:2:3:4")) assertNull(text, Durations.parseChapterClock(text))
    }

    @Test
    fun `reads the digits of any keyboard`() {
        assertEquals(6 * 3600 + 12 * 60, Durations.parse("٦:١٢"))
        assertEquals(843, Durations.parseChapterClock("१४:०३"))
        assertEquals(3 * 3600 + 20 * 60, Durations.parse("٣h ٢٠m"))
    }

    @Test
    fun `has no answer for a number no book reaches`() {
        assertNull(Durations.parse("99999999999999999999:00"))
        assertNull(Durations.parse("900000000h"))
        assertNull(Durations.parseChapterClock("99999999999:00"))
    }

    @Test
    fun `writes times like the iPhone app`() {
        assertEquals("8h 7m", Durations.words(8 * 3600 + 7 * 60 + 59))
        assertEquals("45m", Durations.words(45 * 60))
        assertEquals("0m", Durations.words(-5))
        assertEquals("14:03", Durations.clock(843))
        assertEquals("1:02:41", Durations.clock(3761))
        assertEquals("6:12", Durations.hourMinute(6 * 3600 + 12 * 60))
    }
}
