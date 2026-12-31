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
import live.bookworms.app.library.outlasting
import live.bookworms.rules.Trophy
import live.bookworms.rules.Unlock
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test


/** What you do with your achievements. */
class TrophiesTest {
    @get:Rule val main = MainNow()

    private fun trophy(key: String, pinned: Boolean = false) = Trophy(key, "milestones", listOf(1), value = 1.0, levels = listOf(1), earnedAt = "2026-12-20T10:00:00Z", pinned = pinned)
    private val service = FakeBackend().apply { boards = mapOf(ME to listOf(trophy("bookworm", true), trophy("critic"), trophy("explorer"))) }
    private val notes = Notes()
    private var clock = NOON
    private val trophies by lazy { main.kept(Trophies(service, notes) { clock }) }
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

    @Test fun `a second one keeps the first, also while the page still shows them as they were`() = runBlocking {
        trophies.pin("critic", true, listOf("bookworm"))
        trophies.pin("explorer", true, listOf("bookworm"))
        assertEquals("pinTrophies bookworm, critic, explorer", sent.last())
        assertEquals(Outcome.Failed("You can pin three. Unpin one first."), trophies.pin("night_owl", true, listOf("bookworm")))
        trophies.pin("bookworm", false, listOf("bookworm"))
        assertEquals("pinTrophies critic, explorer", sent.last())
        // The page has them now.
        trophies.pin("critic", false, listOf("explorer", "critic"))
        assertEquals("pinTrophies explorer", sent.last())
    }

    @Test fun `one that didn't save isn't taken for pinned`() = runBlocking {
        service.before = { throw BackendError(500, "XX000", "no") }
        trophies.pin("critic", true, listOf("bookworm"))
        service.before = {}
        trophies.pin("explorer", true, listOf("bookworm"))
        assertEquals("pinTrophies bookworm, explorer", sent.last())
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

    // New ones

    private val worm = Unlock("bookworm", 2, 5, yearly = false, threshold = 5)
    private val critic = Unlock("critic", 1, 1, yearly = false, threshold = 1)
    private val old = Unlock("explorer", 1, 1, yearly = false, threshold = 1, backfilled = true)
    private val asked get() = service.asked.count { it == "newTrophies" }
    private val seen get() = service.asked.count { it == "trophiesSeen" }
    private val now get() = trophies.card.value

    /** Something was saved, and time enough went by for the question. */
    private fun saves() {
        trophies.check()
        main.after(250)
    }

    @Test fun `what's new shows one at a time, and counts as seen once the last is closed`() {
        service.unseen = listOf(worm, critic)
        saves()
        assertEquals(Trophies.Card.One(worm, more = true), now)
        assertEquals(1, trophies.changed.value)
        trophies.dismiss()
        assertEquals(Trophies.Card.One(critic, more = false), now)
        assertEquals("whoever leaves now sees it next time", 0, seen)
        trophies.dismiss()
        assertNull(now)
        assertEquals(1, seen)
        assertEquals(emptyList<Unlock>(), service.unseen)
        trophies.dismiss()
        assertEquals("there was nothing to close", 1, seen)
    }

    @Test fun `what you had earned before there were achievements comes first and in one`() {
        val more = old.copy(key = "night_owl")
        service.unseen = listOf(worm, old, more)
        saves()
        assertEquals(Trophies.Card.Summary(listOf(old, more)), now)
        trophies.dismiss()
        assertEquals(Trophies.Card.One(worm, more = false), now)
        assertEquals(0, seen)
    }

    @Test fun `a few quick changes are one question`() {
        repeat(3) { trophies.check() }
        main.after(249)
        assertEquals(0, asked)
        main.after(1)
        assertEquals(1, asked)
        main.after(5_000)
        assertEquals(1, asked)
    }

    @Test fun `what's saved while it asks is asked about after that`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it == "newTrophies") gate.await() }
        saves()
        repeat(2) { trophies.check() }
        main.after(1_000)
        assertEquals(1, asked)
        gate.complete(Unit)
        main.after(250)
        assertEquals(2, asked)
        main.after(5_000)
        assertEquals(2, asked)
    }

    @Test fun `one shows once, though the database says it until it's seen`() {
        service.unseen = listOf(worm)
        saves()
        saves()
        assertEquals(Trophies.Card.One(worm, more = false), now)
        service.before = { if (it == "trophiesSeen") throw BackendError(null, "offline", "") }
        trophies.dismiss()
        saves()
        assertNull("it couldn't be told, and that's no reason to show it again", now)
        assertEquals(1, trophies.changed.value)
        service.unseen = listOf(worm, critic)
        saves()
        assertEquals(Trophies.Card.One(critic, more = false), now)
    }

    @Test fun `a question that fails is quiet, and the next change asks again`() {
        service.unseen = listOf(worm)
        service.before = { throw BackendError(500, "", "") }
        saves()
        assertNull(now)
        assertNull(notes.now.value)
        service.before = {}
        saves()
        assertEquals(Trophies.Card.One(worm, more = false), now)
    }

    @Test fun `coming back asks, but not again within twenty seconds`() {
        fun back() {
            trophies.cameBack()
            main.after(250)
        }
        back()
        clock = clock.plusSeconds(19)
        back()
        assertEquals(1, asked)
        clock = clock.plusSeconds(1)
        back()
        assertEquals(2, asked)
    }

    @Test fun `whatever saves something for you is reason to ask, and what doesn't save isn't`() = runBlocking {
        trophies
        assertEquals(Outcome.Failed("no"), outlasting(notes) { Outcome.Failed("no") })
        main.after(250)
        assertEquals(0, asked)
        assertEquals(Outcome.Saved, outlasting(notes) { Outcome.Saved })
        main.after(250)
        assertEquals(1, asked)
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
