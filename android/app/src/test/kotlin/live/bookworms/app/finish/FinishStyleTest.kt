package live.bookworms.app.finish

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.Notes
import live.bookworms.rules.FinishMoment
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class FinishStyleTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()
    private val service = FakeBackend()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private fun opened() = main.kept(FinishStyle(service, copies, ME, notes))
    private val offline = BackendError(null, "offline", "")
    private val sent get() = service.asked.filter { it.startsWith("save") }

    /** Somebody is on the page. */
    private fun watching(style: FinishStyle, work: suspend () -> Unit) = runBlocking {
        val page = CoroutineScope(Dispatchers.Unconfined)
        page.launch { style.problem.collect {} }
        try {
            work()
        } finally {
            page.cancel()
        }
    }

    @Test fun `your account's, and without an answer the one from last time`() = runBlocking {
        service.moment = "confetti"
        val first = opened()
        assertEquals("Until it's known", FinishMoment.Stamp, first.now)
        first.load()
        assertEquals(FinishMoment.Confetti, first.now)
        service.before = { throw BackendError(null, "offline", "") }
        val next = opened()
        next.load()
        withTimeout(2_000) { while (next.now != FinishMoment.Confetti) delay(5) }
    }

    @Test fun `never chosen, or one this version doesn't know`() = runBlocking {
        val style = opened()
        style.load()
        assertEquals(FinishMoment.Stamp, style.now)
        service.moment = "fireworks"
        style.load()
        assertEquals(FinishMoment.Stamp, style.now)
    }

    @Test fun `it's only yours to see once it's known`() = runBlocking {
        service.before = { throw offline }
        val first = opened().apply { load() }
        assertFalse(first.known.value)
        service.before = {}
        first.load()
        assertTrue(first.known.value)
        service.before = { throw offline }
        val next = opened()
        withTimeout(2_000) { while (!next.known.value) delay(5) }
    }

    @Test fun `a pick plays once, is saved and is kept`() = runBlocking {
        val style = opened().apply { load() }
        style.pick(FinishMoment.Confetti, "2026-12-30")
        assertEquals(FinishMoment.Confetti, style.now)
        assertEquals(FinishMoment.Confetti to "DEC 30, 2026", notes.moment.value?.let { it.style to it.date })
        assertEquals("confetti", service.moment)
        service.before = { throw offline }
        val next = opened()
        withTimeout(2_000) { while (next.now != FinishMoment.Confetti) delay(5) }
        notes.played()
        style.pick(FinishMoment.Confetti, "2026-12-30")
        assertNull("the same again is nothing new", notes.moment.value)
        assertEquals(1, sent.size)
    }

    @Test fun `one that can't be saved goes back, and says so`() {
        service.moment = "confetti"
        val style = opened()
        runBlocking { style.load() }
        service.before = { if (it.startsWith("save")) throw BackendError(403, "42501", "no") }
        watching(style) {
            style.pick(FinishMoment.None, "2026-12-30")
            assertEquals(FinishMoment.Confetti, style.now)
            assertEquals("Couldn't save that. Check your connection and pick it again.", style.problem.value)
            service.before = {}
            style.pick(FinishMoment.Stamp, "2026-12-30")
            assertNull(style.problem.value)
            assertEquals("stamp", service.moment)
        }
        assertNull(notes.now.value)
    }

    @Test fun `with the page gone a note says it`() {
        val style = opened()
        val held = CompletableDeferred<Unit>()
        service.before = {
            held.await()
            throw offline
        }
        style.pick(FinishMoment.None, "2026-12-30")
        held.complete(Unit)
        assertEquals("Couldn't save what plays when you finish a book. You're offline. Check your connection and try again.", notes.now.value?.text)
    }

    @Test fun `when the answer got lost it asks`() {
        val style = opened()
        service.after = { if (it.startsWith("save")) throw offline }
        watching(style) {
            style.pick(FinishMoment.None, "2026-12-30")
            assertEquals(FinishMoment.None, style.now)
            assertNull(style.problem.value)
        }
    }

    @Test fun `of quick picks the last one stands`() {
        val style = opened()
        val held = CompletableDeferred<Unit>()
        service.before = { held.await() }
        style.pick(FinishMoment.Confetti, "2026-12-30")
        style.pick(FinishMoment.Stamp, "2026-12-30")
        style.pick(FinishMoment.None, "2026-12-30")
        held.complete(Unit)
        assertEquals(FinishMoment.None, style.now)
        assertEquals("none", service.moment)
        assertEquals(2, sent.size)
    }

    @Test fun `an answer from before a pick doesn't take it back`() = runBlocking {
        val style = opened()
        val held = CompletableDeferred<Unit>()
        service.after = { if (it == "finishMoment") held.await() }
        val asking = launch(Dispatchers.Unconfined) { style.load() }
        service.moment = "stamp"
        style.pick(FinishMoment.None, "2026-12-30")
        held.complete(Unit)
        asking.join()
        assertEquals(FinishMoment.None, style.now)
    }

    @Test fun `the buzz is this phone's own, and on at first`() = runBlocking {
        val style = opened()
        assertEquals(true, style.buzzes.value)
        style.buzz(false)
        assertEquals(false, style.buzzes.value)
        assertEquals(listOf<String>(), sent)
        val next = opened()
        withTimeout(2_000) { while (next.buzzes.value) delay(5) }
    }
}
