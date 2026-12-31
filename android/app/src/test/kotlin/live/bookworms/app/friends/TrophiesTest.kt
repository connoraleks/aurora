package live.bookworms.app.friends

import androidx.compose.foundation.layout.size
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Trophy
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test


/** What you do with your achievements. */
class TrophiesTest {
    @get:Rule val main = MainNow()

    private fun trophy(key: String, pinned: Boolean = false) = Trophy(key, "milestones", listOf(1), value = 1.0, levels = listOf(1), earnedAt = "2026-12-20T10:00:00Z", pinned = pinned)
    private val service = FakeBackend().apply { boards = mapOf(ME to listOf(trophy("bookworm", true), trophy("critic"), trophy("explorer"))) }
    private val notes = Notes()
    private val trophies by lazy { main.kept(Trophies(service, notes)) }
    private val sent get() = service.asked.filter { it.startsWith("pin") }
    private val front get() = service.boards.getValue(ME).filter { it.pinned }.map { it.key }

    @Test fun `pins one behind those you have, and takes one off`() = runBlocking {
        assertEquals(Outcome.Saved, trophies.pin("critic", true, listOf("bookworm")))
        assertEquals(listOf("pinTrophies bookworm, critic"), sent)
        assertEquals(1, trophies.changed.value)
        assertEquals(Outcome.Saved, trophies.pin("bookworm", false, listOf("bookworm", "critic")))
        assertEquals(listOf("critic"), front)
        assertEquals(2, trophies.changed.value)
    }

    @Test fun `a fourth waits until one is taken off`() = runBlocking {
        assertEquals(Outcome.Failed("You can pin three. Unpin one first."), trophies.pin("critic", true, listOf("a", "b", "c")))
        assertEquals(emptyList<String>(), sent)
        assertEquals(Outcome.Saved, trophies.pin("c", false, listOf("a", "b", "c")))
    }

    @Test fun `one that didn't save says so`() = runBlocking {
        service.before = { throw BackendError(500, "XX000", "no") }
        assertEquals(Outcome.Failed("Couldn't pin that. Try again."), trophies.pin("critic", true, emptyList()))
        service.before = { throw BackendError(null, "offline", "") }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), trophies.pin("critic", true, emptyList()))
        assertEquals(0, trophies.changed.value)
    }

    @Test fun `when the answer gets lost it's sent once more`() = runBlocking {
        var times = 0
        service.after = { if (times++ == 0) throw BackendError(504, "timeout", "") }
        assertEquals(Outcome.Saved, trophies.pin("critic", true, listOf("bookworm")))
        assertEquals(2, sent.size)
        assertEquals(listOf("bookworm", "critic"), front)
    }

    @Test fun `two taps are one save`() = runBlocking {
        val gate = CompletableDeferred<Unit>()
        service.before = { gate.await() }
        val first = async { trophies.pin("critic", true, listOf("bookworm")) }
        yield()
        assertEquals(Outcome.Busy, trophies.pin("critic", true, listOf("bookworm")))
        gate.complete(Unit)
        assertEquals(Outcome.Saved, first.await())
        assertEquals(1, sent.size)
    }

    @Test fun `it goes on when you leave, and a failure is told`() = runBlocking {
        val gate = CompletableDeferred<Unit>()
        service.before = { gate.await(); throw BackendError(500, "XX000", "no") }
        val left = async { trophies.pin("critic", true, emptyList()) }
        yield()
        left.cancel()
        gate.complete(Unit)
        yield()
        assertEquals("Couldn't pin that. Try again.", notes.now.value?.text)
    }
}
