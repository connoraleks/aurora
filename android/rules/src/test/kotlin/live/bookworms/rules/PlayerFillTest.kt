package live.bookworms.rules

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** What LogProgressSheet.readScreenshot does on the iPhone, line by line. */
class PlayerFillTest {
    private val all = PlayerReading("Chapter 12", 11, chapterElapsed = 843, chapterLeft = 1329, bookLeft = 29220, speed = 1.0)

    @Test
    fun `the book's time left is exact when its length is known`() {
        val fill = PlayerFill.of(all, lengthTyped = "", audioSeconds = 36300)
        assertEquals(PlayerFill("Read Chapter 12 · 14:03 in · 8h 7m left. Check it, then save.", LogMode.TimeLeft, time = "8:07", length = "10:05"), fill)
    }

    @Test
    fun `a length that was typed is left alone`() {
        assertNull(PlayerFill.of(all, "10:30", 36300).length)
        assertEquals("one that isn't a time doesn't count", LogMode.Chapter, PlayerFill.of(all, "ten", null).mode)
        // The iPhone keeps what's typed also when it isn't a time: saving says so.
        assertNull(PlayerFill.of(all, "ten", 36300).length)
    }

    @Test
    fun `time left at another speed becomes the book's own`() {
        val fill = PlayerFill.of(all.copy(bookLeft = 15600, speed = 1.5), "10:05", null)
        assertEquals("6:30", fill.time)
        assertEquals("Read Chapter 12 · 14:03 in · 4h 20m left at 1.5×. Check it, then save.", fill.note)
        assertEquals("Read 4h 20m left at 1.25×. Check it, then save.", PlayerFill.of(PlayerReading(bookLeft = 15600, speed = 1.25), "10:05", null).note)
        assertEquals("Read 4h 20m left at 2×. Check it, then save.", PlayerFill.of(PlayerReading(bookLeft = 15600, speed = 2.0), "10:05", null).note)
    }

    @Test
    fun `without a length the chapter and the time in it place it`() {
        assertEquals(
            PlayerFill("Read Chapter 12 · 14:03 in · 8h 7m left. Check it, then save.", LogMode.Chapter, chapterIndex = 11, chapterTime = "14:03", chapterTimeIsLeft = false, chapterLength = "36:12"),
            PlayerFill.of(all, "", null),
        )
        val left = PlayerFill.of(PlayerReading("Chapter 12", 11, chapterLeft = 1329), "", null)
        assertEquals(PlayerFill("Read Chapter 12. Check it, then save.", LogMode.Chapter, chapterIndex = 11, chapterTime = "22:09", chapterTimeIsLeft = true), left)
        assertEquals(PlayerFill("Read Chapter 12. Check it, then save.", LogMode.Chapter, chapterIndex = 11), PlayerFill.of(PlayerReading("Chapter 12", 11), "", null))
    }

    @Test
    fun `the first chapter is a chapter`() = assertEquals(0, PlayerFill.of(PlayerReading("Prologue", 0), "", null).chapterIndex)

    @Test
    fun `without either it asks for the length`() = assertEquals(
        PlayerFill(
            "Read Epilogue · 8h 7m left. Check it, then save. Add the audiobook's length to finish (it's on the book's page in Audible).",
            LogMode.TimeLeft, time = "8:07",
        ),
        PlayerFill.of(PlayerReading("Epilogue", bookLeft = 29220), "", null),
    )

    @Test
    fun `a chapter it doesn't know fills in nothing`() = assertEquals(
        PlayerFill("Found \"Epilogue\" but not the book's time left. Show the whole title's time left in Audible's player settings, or add this book's chapters on its page."),
        PlayerFill.of(PlayerReading("Epilogue", chapterElapsed = 75), "", 36300),
    )

    @Test
    fun `a picture of something else says what to do`() =
        assertEquals(PlayerFill("Couldn't find the chapter or time left. Screenshot the full player screen."), PlayerFill.of(PlayerReading(), "", 36300))
}
