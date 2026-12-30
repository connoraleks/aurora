package live.bookworms.app.book

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.runtime.saveable.SaverScope
import live.bookworms.app.data.ChapterLists
import live.bookworms.app.data.ME
import live.bookworms.app.data.NewQuote
import live.bookworms.app.data.SavedQuote
import live.bookworms.rules.QuotePlace
import live.bookworms.rules.TextChapter
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class QuoteFormTest {
    private val lists = ChapterLists(listOf(TextChapter("Statues", 0.0), TextChapter("Tides", 40.0), TextChapter("The Other", 70.5)))
    private val saved = SavedQuote("q1", ME, "Beware.", "Mine", 62.0, "p. 170", mine = true)

    private fun TextFieldState.type(words: String) = setTextAndPlaceCursorAtEnd(words)
    private val TextFieldState.typed get() = text.toString()

    /** What the fields do when somebody types. */
    private fun QuoteForm.percent(words: String) {
        percent.type(words)
        percentChanged()
    }
    private fun QuoteForm.page(words: String) {
        page.type(words)
        pageChanged()
    }
    private fun new(start: Double? = 41.27, pages: Int? = 272, chapters: Boolean = true) = QuoteForm(null, pages, start).also { if (chapters) it.knows(lists) }
    private fun QuoteForm.shows() = Triple(percent.typed, page.typed, chapterIndex?.let { chapters[it].title })

    @Test fun `a new one starts where you are`() {
        val form = new()
        assertEquals(Triple("41.3", "112", "Tides"), form.shows())
        assertFalse(form.unsaved)
        form.body.type("  “Beware.”  ")
        assertEquals("to the last digit", NewQuote("Beware.", null, QuotePlace(41.27, "Tides"), onlyMe = false), form.quote())
        assertTrue(form.unsaved)
        assertEquals(Triple("", "", null), new(start = null).shows())
        assertEquals("", new(pages = null).page.typed)
    }

    @Test fun `the percent moves the page and the chapter`() {
        val form = new()
        form.percent("72,5")
        assertEquals(Triple("72,5", "197", "The Other"), form.shows())
        form.body.type("x")
        assertEquals(QuotePlace(72.5, "The Other"), form.quote()!!.place)
        form.percent("150")
        assertEquals("272", form.page.typed)
        assertEquals(QuotePlace(100.0, "The Other"), form.quote()!!.place)
        // Half typed, the others wait.
        form.percent("")
        assertEquals("272", form.page.typed)
    }

    @Test fun `a page you type moves the percent, and names the place in a book without chapters`() {
        val form = new()
        form.page("214")
        assertEquals(Triple("78.7", "214", "The Other"), form.shows())
        form.body.type("x")
        assertEquals(QuotePlace(78.68, "The Other"), form.quote()!!.place)
        val plain = new(chapters = false)
        plain.body.type("x")
        plain.page("214")
        assertEquals(QuotePlace(78.68, "p. 214"), plain.quote()!!.place)
        plain.page("999")
        assertEquals(QuotePlace(100.0, "p. 999"), plain.quote()!!.place)
        // Then the percent again, and the page is only worked out.
        plain.percent("50")
        assertEquals(QuotePlace(50.0, null), plain.quote()!!.place)
    }

    @Test fun `a chapter goes to its end, unless you're in it`() {
        val form = new()
        form.body.type("x")
        form.pickChapter(1)
        assertEquals(QuotePlace(41.27, "Tides"), form.quote()!!.place)
        form.pickChapter(0)
        assertEquals(Triple("40", "109", "Statues"), form.shows())
        form.percent("10")
        form.pickChapter(1)
        assertEquals("up to the whole percent after it", "71", form.percent.typed)
        form.pickChapter(null)
        assertEquals(QuotePlace(71.0, null), form.quote()!!.place)
    }

    @Test fun `what the fields fill in for each other isn't something you typed`() {
        val form = new()
        form.percent("50")
        form.pageChanged()
        form.percentChanged()
        form.body.type("x")
        assertEquals(QuotePlace(50.0, "Tides"), form.quote()!!.place)
        assertEquals("50", form.percent.typed)
    }

    @Test fun `one that's changed keeps its place until you change it`() {
        val form = QuoteForm(saved, 272, 10.0).also { it.knows(lists) }
        assertEquals(Triple("62", "170", null), form.shows())
        assertFalse(form.unsaved)
        form.note.type("")
        form.onlyMe = true
        assertEquals(NewQuote("Beware.", null, QuotePlace(62.0, "p. 170"), onlyMe = true), form.quote())
        form.percent("63")
        assertEquals(QuotePlace(63.0, "Tides"), form.quote()!!.place)
        assertEquals("Tides", QuoteForm(saved.copy(placeLabel = "Tides"), 272, null).also { it.knows(lists) }.shows().third)
        // From somebody's other copy: its name stays.
        assertEquals(QuotePlace(62.0, "Kapitel 9"), QuoteForm(saved.copy(placeLabel = "Kapitel 9"), 272, null).also { it.knows(lists) }.quote()!!.place)
    }

    @Test fun `naming the chapter of one from another edition doesn't move it`() {
        // Page 170 of 272 then, and this copy has 500.
        val form = QuoteForm(saved, 500, null).also { it.knows(lists) }
        form.pickChapter(1)
        assertEquals(Triple("62", "170", "Tides"), form.shows())
        assertEquals(QuotePlace(62.0, "Tides"), form.quote()!!.place)
        val saver = QuoteForm.saver(saved, 500, null)
        val again = saver.restore(with(saver) { SaverScope { true }.save(form) }!!)!!.also { it.knows(lists) }
        assertEquals(QuotePlace(62.0, "Tides"), again.quote()!!.place)
        form.pickChapter(null)
        assertEquals("its page names it again", QuotePlace(62.0, "p. 170"), form.quote()!!.place)
        form.page("171")
        assertEquals(QuotePlace(34.2, "Statues"), form.quote()!!.place)
    }

    @Test fun `chapters that come late fit what you typed`() {
        val form = new(chapters = false)
        form.percent("80")
        form.knows(lists)
        assertEquals("The Other", form.shows().third)
        form.pickChapter(null)
        form.knows(lists)
        assertNull("and change nothing you did", form.chapterIndex)
    }

    @Test fun `what can't be saved says why, until it's changed`() {
        val form = new(start = null)
        assertFalse(form.ready)
        form.body.type("x".repeat(1001))
        assertFalse(form.ready)
        assertTrue(form.over)
        form.body.type("Beware.")
        assertTrue(form.ready)
        assertNull(form.quote())
        assertEquals(QuoteField.Place to "Say where in the book it is, so it stays hidden from friends who haven't got there. Or keep it to Only me.", form.wrong)
        form.onlyMe = true
        assertNull(form.wrong)
        assertEquals(QuotePlace(), form.quote()!!.place)
        form.note.type("n".repeat(501))
        assertNull(form.quote())
        assertEquals(QuoteField.Note to "Notes can be 500 characters at most. This one is 501.", form.wrong)
        form.note.type("n")
        form.failed("You're offline.")
        assertEquals(QuoteField.Save to "You're offline.", form.wrong)
        form.body.type("Beware!")
        assertNull(form.wrong)
    }

    @Test fun `all of it is there after Android closed the app`() {
        val form = new()
        form.body.type("Beware.")
        form.note.type("Mine")
        form.onlyMe = true
        form.page("214")
        val saver = QuoteForm.saver(null, 272, 41.27)
        val again = saver.restore(with(saver) { SaverScope { true }.save(form) }!!)!!
        again.knows(lists)
        again.pageChanged()
        again.percentChanged()
        assertEquals(form.quote(), again.quote())
        assertEquals(form.shows(), again.shows())
        assertTrue(again.unsaved)
        // Untouched it still is where you were.
        val fresh = saver.restore(with(saver) { SaverScope { true }.save(new().also { it.body.type("x") }) }!!)!!
        fresh.knows(lists)
        assertEquals(QuotePlace(41.27, "Tides"), fresh.quote()!!.place)
    }
}
