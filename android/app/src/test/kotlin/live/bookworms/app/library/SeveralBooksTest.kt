package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.MainNow
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.Format
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Changes to several books at once. */
class SeveralBooksTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply {
        books = listOf(row("Piranesi", percent = 41.0, id = "c1"), row("Circe", "want_to_read", id = "c2"), row("Emma", "finished", 100.0, finished = "2026-05-01", id = "c3").copy(format = "ebook"))
    }
    private val shelf by lazy { main.kept(ShelfModel(service, SavedCopies(File(folder.root, "copies")), ME) { 0L }) }
    private val notes = Notes()
    private val actions by lazy { main.kept(BookActions(service, shelf, notes, today = { "2026-12-29" })) }

    private fun opened(work: suspend CoroutineScope.() -> Unit) = runBlocking {
        shelf.load()
        service.asked.clear()
        work()
    }

    private suspend fun until(what: suspend () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun all() = shelf.books.value!!
    private fun statuses() = all().associate { it.id to it.status }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    /** The answer to a question that starts with [part] gets lost, once it's done. */
    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw lost }
    }

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")

    @Test fun `they move at once and in one go, those that stand there already stay, and Undo brings each back`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("moveBooks")) answer.await() }
        val before = all()
        val moving = async { actions.moveAll(all(), "want_to_read") }
        until { asked("moveBooks").isNotEmpty() }
        assertEquals(listOf("moveBooks c1,c3 want_to_read"), service.asked)
        assertEquals("shown before it's saved", setOf("want_to_read"), statuses().values.toSet())
        assertEquals("a second tap does nothing", Outcome.Busy, actions.moveAll(before, "reading"))
        assertNull(notes.now.value)
        answer.complete(Unit)
        assertEquals(Outcome.Saved, moving.await())
        assertEquals("Moved 2 books to Want to read", notes.now.value?.text)
        notes.undo()
        until { statuses() == before.associate { it.id to it.status } && shelf.undone.value == 1 }
        assertEquals("2026-05-01", shelf.row("c3")?.finishedOn)
    }

    @Test fun `read is read before, on a day you don't remember`() = opened {
        assertEquals(Outcome.Saved, actions.moveAll(all().filter { it.id != "c3" }, "finished"))
        assertEquals("Moved 2 books to Read", notes.now.value?.text)
        assertEquals(listOf("finished" to null, "finished" to null), listOf("c1", "c2").map { shelf.row(it)!!.let { row -> row.status to row.finishedOn } })
        assertEquals("the day of one you finished stays", "2026-05-01", shelf.row("c3")?.finishedOn)
        assertNull("nothing was finished today", notes.moment.value)
    }

    @Test fun `when they all stand there already nothing is asked`() = opened {
        assertEquals(Outcome.Saved, actions.moveAll(listOf(shelf.row("c2")!!), "want_to_read"))
        assertEquals(emptyList<String>(), service.asked)
        assertEquals("Already on Want to read.", notes.now.value?.text)
    }

    @Test fun `none that moved go back, and it says so`() = opened {
        fails("moveBooks", broken)
        assertEquals(Outcome.Failed("The books didn't move. Try again."), actions.moveAll(all(), "want_to_read"))
        assertEquals(listOf("reading", "want_to_read", "finished"), statuses().values.toList())
        assertNull(notes.now.value)
        fails("moveBooks", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), actions.moveAll(all(), "want_to_read"))
    }

    @Test fun `when only some moved those stay, with their Undo, and it says how many didn't`() = opened {
        service.movesUntil = 1
        assertEquals(Outcome.Failed("1 of 2 books didn't move. ${BookActions.OFFLINE}"), actions.moveAll(all(), "want_to_read"))
        assertEquals(listOf("want_to_read", "want_to_read", "finished"), statuses().values.toList())
        assertEquals("Moved 1 book to Want to read", notes.now.value?.text)
        notes.undo()
        until { statuses()["c1"] == "reading" }
    }

    @Test fun `when the answer is lost the database says what moved, and there's no way back`() = opened {
        loses("moveBooks")
        assertEquals(Outcome.Saved, actions.moveAll(all(), "want_to_read"))
        assertEquals("Moved 2 books to Want to read", notes.now.value?.text)
        assertNull(notes.now.value?.undo)
    }

    @Test fun `one that left on another device isn't counted`() = opened {
        val before = all()
        service.books = service.books.filter { it.id != "c1" }
        assertEquals(Outcome.Saved, actions.moveAll(before, "want_to_read"))
        assertEquals("Moved 1 book to Want to read", notes.now.value?.text)
        until { shelf.row("c1") == null }
    }

    @Test fun `an Undo that fails says so`() = opened {
        actions.moveAll(all(), "want_to_read")
        fails("undoMoves", broken)
        notes.undo()
        until { notes.now.value?.text == "That didn't save. Try again." }
        assertEquals(setOf("want_to_read"), statuses().values.toSet())
    }

    @Test fun `a format for all, and Undo gives each the one it had`() = opened {
        assertEquals(Outcome.Saved, actions.setFormats(all(), Format.Audiobook))
        assertEquals("Set 3 books to Audiobook", notes.now.value?.text)
        assertEquals(setOf("audiobook"), all().map { it.format }.toSet())
        notes.undo()
        until { all().map { it.format } == listOf(null, null, "ebook") }
        until { shelf.undone.value == 1 }
        assertEquals(Outcome.Saved, actions.setFormats(all(), null))
        assertEquals("Took the format off 3 books", notes.now.value?.text)
        assertNull(shelf.row("c3")?.format)
    }

    @Test fun `a format that didn't save goes back, and a lost answer is looked up`() = opened {
        fails("setFormat", broken)
        assertEquals(Outcome.Failed("That didn't save. Try again."), actions.setFormats(all(), Format.Audiobook))
        assertEquals(listOf(null, null, "ebook"), all().map { it.format })
        service.before = {}
        loses("setFormat")
        assertEquals(Outcome.Saved, actions.setFormats(all(), Format.Audiobook))
        assertEquals("Set 3 books to Audiobook", notes.now.value?.text)
    }

    @Test fun `they're removed together, and an open page of one doesn't wonder where it went`() = opened {
        assertEquals(Outcome.Saved, actions.removeAll(all().take(2)))
        assertEquals(listOf("removeCopies c1,c2"), asked("removeCopies"))
        assertEquals(listOf("c3"), all().map { it.id })
        assertEquals("Removed 2 books", notes.now.value?.text)
        assertNull(notes.now.value?.undo)
        notes.clear()
        actions.tellGone("c1")
        assertNull(notes.now.value)
    }

    @Test fun `those that couldn't be removed stay, and it says so`() = opened {
        fails("removeCopies", broken)
        assertEquals(Outcome.Failed("The books weren't removed. Try again."), actions.removeAll(all()))
        assertEquals(3, all().size)
        actions.tellGone("c1")
        assertTrue("it's still yours, so its page would say when it goes", notes.now.value != null)
        // A part of them went before it broke.
        service.before = {
            if (it.startsWith("removeCopies")) {
                service.books = service.books.filter { book -> book.id != "c1" }
                throw broken
            }
        }
        assertEquals(Outcome.Failed("2 of 3 books weren't removed. Try again."), actions.removeAll(all()))
        assertEquals(listOf("c2", "c3"), all().map { it.id })
    }

    @Test fun `a lost answer to removing them is looked up`() = opened {
        loses("removeCopies")
        assertEquals(Outcome.Saved, actions.removeAll(all()))
        assertEquals("Removed 3 books", notes.now.value?.text)
    }

    @Test fun `a thousand books move without the phone holding still`() = opened {
        service.books = List(2_000) { row("Book $it", "want_to_read", id = "b$it") }
        shelf.refresh()
        val began = System.nanoTime()
        assertEquals(Outcome.Saved, actions.moveAll(all(), "reading"))
        assertTrue((System.nanoTime() - began) / 1_000_000 < 10_000)
    }
}
