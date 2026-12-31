package live.bookworms.app.library

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import live.bookworms.rules.FinishMoment
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class NotesTest {
    private val notes = Notes()

    /** The screen shows notes for as long as they last. */
    private fun shown(test: suspend TestScope.() -> Unit) = runTest {
        backgroundScope.launch { notes.run() }
        test()
    }

    private fun TestScope.after(ms: Long) {
        advanceTimeBy(ms)
        runCurrent()
    }

    @Test fun `a note goes after 4 seconds, and after 7 with an Undo`() = shown {
        notes.show("Saved")
        after(3_900)
        assertEquals("Saved", notes.now.value?.text)
        after(200)
        assertNull(notes.now.value)
        notes.show("Moved", undo = {})
        after(6_900)
        assertEquals("Moved", notes.now.value?.text)
        after(200)
        assertNull(notes.now.value)
    }

    @Test fun `a newer note takes the older one's place, with its own time`() = shown {
        notes.show("One")
        after(3_000)
        notes.show("Two")
        after(3_000)
        assertEquals("Two", notes.now.value?.text)
        after(1_100)
        assertNull(notes.now.value)
    }

    @Test fun `the same words twice are two notes`() = shown {
        notes.show("One")
        val first = notes.now.value
        after(3_000)
        notes.show("One")
        assertEquals(false, first == notes.now.value)
        after(3_000)
        assertEquals("One", notes.now.value?.text)
    }

    @Test fun `a note waits under the finish moment`() = shown {
        notes.show("Finished. Nice one!", undo = {})
        notes.play(FinishMoment.Confetti, "2026-12-29")
        after(60_000)
        assertEquals("Finished. Nice one!", notes.now.value?.text)
        assertEquals("DEC 29, 2026", notes.moment.value?.date)
        notes.played()
        after(6_900)
        assertEquals("Finished. Nice one!", notes.now.value?.text)
        after(200)
        assertNull(notes.now.value)
    }

    @Test fun `a note waits under a card, and has its whole time after it`() = shown {
        notes.show("Finished. Nice one!", undo = {})
        after(400)
        notes.covered(true)
        after(60_000)
        assertEquals("Finished. Nice one!", notes.now.value?.text)
        notes.covered(false)
        after(6_900)
        assertEquals("Finished. Nice one!", notes.now.value?.text)
        after(200)
        assertNull(notes.now.value)
    }

    @Test fun `Undo runs once`() = shown {
        var undone = 0
        notes.show("Moved", undo = { undone++ })
        notes.undo()
        notes.undo()
        assertEquals(1, undone)
        assertNull(notes.now.value)
    }

    @Test fun `a note's button can be another way on`() = shown {
        var done = 0
        notes.show("Sorted by title, so it went back.", "Use My order") { done++ }
        assertEquals("Use My order", notes.now.value?.button)
        after(6_900)
        notes.undo()
        notes.undo()
        assertEquals(1, done)
        assertNull(notes.now.value)
    }

    @Test fun `nothing plays when that's what you chose`() = shown {
        notes.play(FinishMoment.None, "2026-12-29")
        assertNull(notes.moment.value)
    }
}
