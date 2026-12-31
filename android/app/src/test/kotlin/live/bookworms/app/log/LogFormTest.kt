package live.bookworms.app.log

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.saveable.SaverScope
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.NewLog
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.library.row
import live.bookworms.rules.AudioChapter
import live.bookworms.rules.Format
import live.bookworms.rules.LogEntry
import live.bookworms.rules.LogMode
import live.bookworms.rules.ProgressUnit
import live.bookworms.rules.TextChapter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LogFormTest {
    private fun copy(format: String? = "physical", percent: Double = 41.0, pages: Int? = 272, seconds: Int? = null): ShelfRow =
        row("Piranesi", percent = percent, id = "c1").copy(format = format, totalPages = pages, totalSeconds = seconds)

    private fun TextFieldState.type(words: String) = setTextAndPlaceCursorAtEnd(words)
    private val TextFieldState.typed get() = text.toString()

    private val lists = ChapterLists(
        text = listOf(TextChapter("One", 0.0), TextChapter("Two", 40.0), TextChapter("Three", 70.0)),
        audio = listOf(AudioChapter("One", 0.0), AudioChapter("Two", 4_000.0), AudioChapter("Three", 7_000.0)),
        audioSeconds = 10_000,
    )

    // Where it opens

    @Test fun `it opens on the way you read it`() {
        val starts = listOf("physical", "ebook", "audiobook", null).associateWith { LogForm(copy(it)) }
        assertEquals(listOf(Format.Physical, Format.Ebook, Format.Audiobook, null), starts.values.map { it.format })
        assertEquals(listOf(LogMode.Page, LogMode.Percent, LogMode.TimeLeft, LogMode.Percent), starts.values.map { it.mode })
    }

    @Test fun `on paper it opens in percent for who counts in percent`() {
        val starts = listOf("physical", "ebook", "audiobook").map { LogForm(copy(it), usually = ProgressUnit.Percent) }
        assertEquals(listOf(LogMode.Percent, LogMode.Percent, LogMode.TimeLeft), starts.map { it.mode })
        assertEquals(LogMode.Percent, starts.last().apply { pick(Format.Physical) }.mode)
        assertEquals("a pick stands", LogMode.Page, starts.first().apply { pick(LogMode.Page) }.mode)
    }

    @Test fun `your place and the size of your copy are filled in`() {
        val paper = LogForm(copy(percent = 41.8))
        assertEquals(listOf("41", "", "272", ""), listOf(paper.percent, paper.page, paper.pages, paper.length).map { it.typed })
        assertEquals(114, paper.fromPage)
        assertEquals("10:05", LogForm(copy("audiobook", seconds = 36_300)).length.typed)
        val new = LogForm(copy(null, 0.0, null))
        assertEquals(listOf("", "", ""), listOf(new.percent, new.pages, new.length).map { it.typed })
        assertNull(new.fromPage)
    }

    @Test fun `another format starts its own usual way, and keeps the note`() {
        val form = LogForm(copy())
        form.note.type("The albatross!")
        form.log()
        assertEquals(LogEntry.Words.PAGE, form.wrong?.words)
        form.pick(Format.Audiobook)
        assertEquals(LogMode.TimeLeft, form.mode)
        assertNull(form.wrong)
        assertEquals("The albatross!", form.note.typed)
    }

    // From a screenshot of the player

    @Test fun `a player's picture fills in the time left`() {
        val form = LogForm(copy("audiobook", seconds = 36_300))
        form.pick(LogMode.Percent)
        form.fill(PictureText.Words("Chapter 12\n14:03\t4h 20m left\t-22:09\n1.5x"))
        assertEquals(LogMode.TimeLeft, form.mode)
        assertEquals(listOf("6:30", "10:05"), listOf(form.time.typed, form.length.typed))
        assertEquals("Read Chapter 12 · 14:03 in · 4h 20m left at 1.5×. Check it, then save.", form.pictureNote)
        assertEquals(12_900, form.log()!!.positionSeconds)
    }

    @Test fun `or the chapter and the time in it`() {
        val form = LogForm(copy("audiobook", seconds = null))
        form.knows(lists.copy(audio = emptyList(), audioSeconds = null))
        form.fill(PictureText.Words("Two\n14:03\n-22:09"))
        assertEquals(LogMode.Chapter to 1, form.mode to form.chapterIndex)
        assertEquals(listOf("14:03", "36:12"), listOf(form.chapterTime.typed, form.chapterLength.typed))
        form.fill(PictureText.Words("Three\n-22:09"))
        assertEquals(2 to true, form.chapterIndex to form.chapterTimeIsLeft)
        assertEquals("22:09", form.chapterTime.typed)
    }

    @Test fun `a picture of something else changes nothing but the words`() {
        val form = LogForm(copy("audiobook", seconds = 36_300))
        form.pick(LogMode.Percent)
        form.time.type("4:00")
        for ((said, words) in listOf(
            PictureText.Words("Milk, eggs") to "Couldn't find the chapter or time left. Screenshot the full player screen.",
            PictureText.Unopened to "Couldn't open that picture.",
            PictureText.Unread to "Couldn't read that picture. Try another screenshot, or type the time.",
        )) {
            form.fill(said)
            assertEquals(words, form.pictureNote)
            assertEquals(LogMode.Percent to "4:00", form.mode to form.time.typed)
        }
    }

    // Saving

    @Test fun `a page`() {
        val form = LogForm(copy())
        form.page.type("136")
        assertEquals("Saves as 50%", form.summary)
        assertEquals("What's the same as your copy isn't written again", NewLog("physical", 50.0, page = 136), form.log())
        form.pages.type("300")
        assertEquals(NewLog.Copy(totalPages = 300), form.log()!!.copy)
    }

    @Test fun `it's how you read it from now on`() {
        val form = LogForm(copy(null, 10.0, null))
        form.percent.type("20")
        assertNull(form.log())
        assertEquals(Wrong(LogField.Format, "Pick Paper, Ebook or Audiobook first."), form.wrong)
        form.pick(Format.Ebook)
        form.percent.type("20")
        assertEquals(NewLog("ebook", 20.0, copy = NewLog.Copy()), form.log())
    }

    @Test fun `saved as it opens, your place stays to the last digit`() {
        assertEquals(41.87, LogForm(copy("ebook", 41.87)).log()!!.percent, 0.0)
    }

    @Test fun `dragging writes the number`() {
        val form = LogForm(copy("ebook", 41.87))
        assertEquals(41.87f, form.slider, 0.01f)
        form.slide(63.4f)
        assertEquals("63", form.percent.typed)
        assertEquals(63.0, form.log()!!.percent, 0.0)
        form.percent.type("no")
        assertEquals(0f, form.slider)
        form.slide(0f)
        assertEquals("0", form.percent.typed)
    }

    @Test fun `each thing that's missing is told where it is`() {
        fun wrong(form: LogForm, fill: LogForm.() -> Unit): Wrong? = form.apply(fill).run {
            assertNull(log())
            wrong
        }
        assertEquals(Wrong(LogField.Percent, LogEntry.Words.PERCENT), wrong(LogForm(copy("ebook"))) { percent.type("140") })
        assertEquals(Wrong(LogField.Page, LogEntry.Words.PAGE), wrong(LogForm(copy())) {})
        assertEquals(Wrong(LogField.Pages, LogEntry.Words.PAGES), wrong(LogForm(copy(pages = null))) { page.type("12") })
        assertEquals(Wrong(LogField.Page, LogEntry.Words.PAST_THE_END), wrong(LogForm(copy())) { page.type("273") })
        assertEquals(Wrong(LogField.Time, LogEntry.Words.TIME), wrong(LogForm(copy("audiobook"))) {})
        assertEquals(Wrong(LogField.Length, LogEntry.Words.LENGTH), wrong(LogForm(copy("audiobook"))) { time.type("6:12") })
        assertEquals(Wrong(LogField.Time, LogEntry.Words.TOO_LONG), wrong(LogForm(copy("audiobook", seconds = 3600))) { time.type("6:12") })
        assertEquals(Wrong(LogField.Chapter, LogEntry.Words.PICK_CHAPTER), wrong(LogForm(copy())) { pick(LogMode.Chapter) })
        assertEquals(Wrong(LogField.Minutes, LogEntry.Words.MINUTES), wrong(LogForm(copy())) { minutes.type("2000") })
        assertEquals(Wrong(LogField.ChapterTime, LogEntry.Words.CHAPTER_TIME), wrong(LogForm(copy("audiobook")).apply { knows(lists) }) { pick(LogMode.Chapter); chapterTime.type("14") })
    }

    @Test fun `what was wrong is gone once it's changed`() {
        val form = LogForm(copy())
        form.log()
        form.page.type("1")
        assertNull(form.wrong)
        form.failed("Couldn't save. You're offline. Check your connection and try again.")
        assertEquals(LogField.Save, form.wrong?.field)
        assertEquals("1", form.page.typed)
    }

    @Test fun `no time left finishes it`() {
        val form = LogForm(copy("audiobook", seconds = 36_300))
        form.time.type("0:00")
        assertEquals("Saves as 100%", form.summary)
        assertEquals(NewLog("audiobook", 100.0, positionSeconds = 36_300), form.log())
    }

    @Test fun `ten pages on`() {
        val form = LogForm(copy(percent = 41.8))
        form.add(10)
        assertEquals("124", form.page.typed)
        form.add(50)
        form.add(50)
        form.add(50)
        assertEquals("272", form.page.typed)
    }

    // Chapters

    @Test fun `chapters open at yours, and bring the audiobook's length`() {
        val form = LogForm(copy("audiobook", 41.0))
        form.knows(lists)
        assertEquals(1, form.chapterIndex)
        assertEquals("2:46", form.length.typed)
        form.pick(LogMode.Chapter)
        assertEquals("Saves as 40% · Chapter Two", form.summary)
        form.chapterTime.type("25:00")
        assertEquals(NewLog("audiobook", 55.0, positionSeconds = 5500, chapter = "Chapter Two", copy = NewLog.Copy(totalSeconds = 10_000)), form.log())
    }

    @Test fun `chapters that come late change nothing you picked`() {
        val form = LogForm(copy("audiobook", 41.0, seconds = 9_000))
        form.knows(lists)
        assertEquals("2:30", form.length.typed)
        form.pickChapter(2)
        form.knows(lists)
        assertEquals(2, form.chapterIndex)
        val paper = LogForm(copy())
        paper.knows(lists)
        assertEquals("Only an audiobook has a length", "", paper.length.typed)
    }

    // The time read, and the note

    @Test fun `the timer's time is filled in, unless it was left on`() {
        val timed = LogForm(copy(), timedMinutes = 25, timing = true)
        assertEquals("25", timed.minutes.typed)
        timed.page.type("136")
        assertEquals(25, timed.log()!!.minutes)
        val forgotten = LogForm(copy(), timedMinutes = 600, timing = true)
        assertEquals("", forgotten.minutes.typed)
        assertTrue(forgotten.minutesNote.startsWith("Your timer ran for 10 hr"))
        assertEquals("Counts toward a minutes goal and your hours.", LogForm(copy()).minutesNote)
    }

    @Test fun `only a note that was typed would be lost`() {
        val form = LogForm(copy())
        assertFalse(form.unsaved)
        form.page.type("12")
        form.note.type("  ")
        assertFalse(form.unsaved)
        form.note.type("Oh no")
        assertTrue(form.unsaved)
    }

    @Test fun `finished needs no page, and says how you read it only when you picked that here`() {
        val form = LogForm(copy(null, 10.0))
        form.note.type("What an ending")
        form.minutes.type("30")
        assertEquals(LastStretch(null, "What an ending", 30), form.finish())
        form.pick(Format.Ebook)
        assertEquals(Format.Ebook, form.finish()!!.format)
        form.minutes.type("soon")
        assertNull(form.finish())
        assertEquals(LogField.Minutes, form.wrong?.field)
    }

    // The phone closed the app

    @Test fun `it comes back as it was`() {
        val form = LogForm(copy(), timedMinutes = 25, timing = true)
        form.pick(Format.Audiobook)
        form.pick(LogMode.Chapter)
        form.knows(lists)
        form.pickChapter(2)
        form.chapterTimeIsLeft = true
        form.chapterTime.type("5:00")
        form.note.type("Oh no")
        val saver = LogForm.saver(copy(), timedMinutes = 31, timing = true, usually = ProgressUnit.Pages)
        val again = saver.restore(with(saver) { SaverScope { true }.save(form)!! })!!
        assertEquals(listOf(Format.Audiobook, LogMode.Chapter, 2, true), listOf(again.format, again.mode, again.chapterIndex, again.chapterTimeIsLeft))
        assertEquals(listOf("5:00", "Oh no", "25", "272"), listOf(again.chapterTime, again.note, again.minutes, again.pages).map { it.typed })
        again.knows(lists)
        assertEquals(form.log(), again.log())
    }

    // Counting

    @Test fun `it knows that a screenshot filled it in, also after the phone closed the app`() {
        val form = LogForm(copy("audiobook", seconds = 36_300))
        form.fill(PictureText.Words("Milk, eggs"))
        assertFalse("nothing came of that one", form.pictured)
        form.fill(PictureText.Words("Chapter 12\n14:03\t4h 20m left\t-22:09\n1.5x"))
        assertTrue(form.pictured)
        val saver = LogForm.saver(copy("audiobook", seconds = 36_300), timedMinutes = null, timing = false, usually = ProgressUnit.Pages)
        assertTrue(saver.restore(with(saver) { SaverScope { true }.save(form)!! })!!.pictured)
    }
}
