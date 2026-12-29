package live.bookworms.app.timer

import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.RunningTimer
import live.bookworms.app.library.Notes
import live.bookworms.app.library.row
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class TimerModelTest {
    @get:Rule val main = MainNow()

    private val piranesi = row("Piranesi", percent = 41.0, author = "Susanna Clarke", id = "c1")
    private val circe = row("Circe", id = "c2")
    private val service = FakeBackend().apply {
        books = listOf(piranesi, circe)
        now = "2026-12-29T10:00:00Z"
    }
    private var at = Instant.parse("2026-12-29T10:00:00Z")
    private val notes = Notes()
    private val timer by lazy { main.kept(TimerModel(service, notes) { at }) }

    private fun opened(running: RunningTimer? = null, work: suspend CoroutineScope.() -> Unit) = runBlocking {
        service.timer = running
        timer.refresh()
        service.asked.clear()
        work()
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun running(paused: String? = null, seconds: Int = 0) = RunningTimer("c1", "book-c1", "Piranesi", "Susanna Clarke", "2026-12-29T09:30:00Z", paused, seconds)
    private fun shown() = timer.now.value
    private fun elapsed() = shown()!!.elapsed(at)
    private val lost = BackendError(null, "offline", "")

    @Test fun `the clock goes by the account's times, not by when the app opened`() = opened(running(seconds = 60)) {
        assertEquals(29 * 60, elapsed())
        at = at.plusSeconds(5)
        assertEquals(29 * 60 + 5, elapsed())
    }

    @Test fun `none, and none to pause or stop`() = opened {
        assertNull(shown())
        timer.pause()
        timer.resume()
        timer.discard()
        assertEquals(emptyList<String>(), service.asked)
    }

    @Test fun `starting shows at once, and then what the account says`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("startTimer")) answer.await() }
        val starting = async { timer.start(piranesi) }
        until { service.asked.isNotEmpty() }
        assertEquals("c1" to "Piranesi", shown()!!.run { shelfId to title })
        assertEquals(0, elapsed())
        service.now = "2026-12-29T10:00:02Z"
        answer.complete(Unit)
        starting.await()
        assertEquals("2026-12-29T10:00:02Z", shown()!!.startedAt)
        assertEquals("The phone's clock is behind", 0, elapsed())
    }

    @Test fun `another book takes the timer over`() = opened(running()) {
        timer.start(circe)
        assertEquals("c2", shown()!!.shelfId)
        assertEquals(0, elapsed())
    }

    @Test fun `the book that's being timed isn't started again`() = opened(running()) {
        timer.start(piranesi)
        assertEquals(emptyList<String>(), service.asked)
    }

    @Test fun `it couldn't start, so there is none, and it says so`() = opened {
        service.before = { throw lost }
        timer.start(piranesi)
        assertNull(shown())
        assertEquals("Couldn't start the timer. Check your connection.", notes.now.value?.text)
    }

    @Test fun `pausing stops the clock at once`() = opened(running()) {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "pauseTimer") answer.await() }
        val pausing = async { timer.pause() }
        until { service.asked.isNotEmpty() }
        at = at.plusSeconds(90)
        assertEquals(30 * 60, elapsed())
        assertTrue(shown()!!.isPaused)
        // Already on its way.
        timer.pause()
        answer.complete(Unit)
        pausing.await()
        assertEquals(1, service.asked.count { it == "pauseTimer" })
        assertTrue(shown()!!.isPaused)
    }

    @Test fun `a pause that failed goes on counting`() = opened(running()) {
        service.before = { throw lost }
        timer.pause()
        assertFalse(shown()!!.isPaused)
        at = at.plusSeconds(10)
        assertEquals(30 * 60 + 10, elapsed())
        assertEquals("Couldn't pause the timer.", notes.now.value?.text)
    }

    @Test fun `resuming leaves the pause out`() = opened(running(paused = "2026-12-29T09:50:00Z", seconds = 60)) {
        assertEquals(19 * 60, elapsed())
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "resumeTimer") answer.await() }
        val resuming = async { timer.resume() }
        until { service.asked.isNotEmpty() }
        assertEquals(19 * 60, elapsed())
        at = at.plusSeconds(5)
        assertEquals(19 * 60 + 5, elapsed())
        service.timer = running(seconds = 60)
        answer.complete(Unit)
        resuming.await()
        assertEquals("As the account says", 29 * 60 + 5, elapsed())
    }

    @Test fun `it couldn't go on`() = opened(running(paused = "2026-12-29T09:50:00Z")) {
        service.before = { throw lost }
        timer.resume()
        assertTrue(shown()!!.isPaused)
        assertEquals("Couldn't start the timer again.", notes.now.value?.text)
    }

    /** The pause's answer, and what the account said after it, come while a newer tap is on its way. */
    @Test fun `paused and on again at once`() = opened(running()) {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "pauseTimer") answer.await() }
        val pausing = async { timer.pause() }
        until { service.asked.isNotEmpty() }
        val resuming = async { timer.resume() }
        until { !shown()!!.isPaused }
        answer.complete(Unit)
        pausing.await()
        resuming.await()
        assertEquals(listOf("pauseTimer", "resumeTimer"), service.asked.filter { it != "timer" })
        assertFalse(shown()!!.isPaused)
    }

    @Test fun `the second of two failed, so the first one's shows`() = opened(running()) {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "pauseTimer") answer.await() else throw lost }
        val pausing = async { timer.pause() }
        until { service.asked.isNotEmpty() }
        val resuming = async { timer.resume() }
        until { !shown()!!.isPaused }
        answer.complete(Unit)
        pausing.await()
        resuming.await()
        assertTrue(shown()!!.isPaused)
        assertEquals("Couldn't start the timer again.", notes.now.value?.text)
    }

    @Test fun `it was saved, but the answer got lost`() = opened(running()) {
        service.after = { if (it == "pauseTimer" || it == "discardTimer") throw lost }
        timer.pause()
        assertTrue(shown()!!.isPaused)
        timer.discard()
        assertNull(shown())
        assertNull(notes.now.value)
    }

    @Test fun `the minutes to log`() = opened(running()) {
        assertEquals(30, timer.minutes("c1"))
        assertNull(timer.minutes("c2"))
        at = Instant.parse("2026-12-29T09:30:20Z")
        assertEquals("Under half a minute is no time", null, timer.minutes("c1"))
    }

    @Test fun `thrown away`() = opened(running()) {
        timer.discard()
        assertNull(shown())
        assertNull(service.timer)
    }

    @Test fun `it couldn't be thrown away, so it's still there`() = opened(running()) {
        service.before = { throw lost }
        timer.discard()
        assertEquals("c1", shown()?.shelfId)
        assertEquals("Couldn't discard the timer.", notes.now.value?.text)
    }

    @Test fun `a log of the book ends it, one of another book doesn't`() = opened(running()) {
        timer.logged("c2")
        assertEquals("c1", shown()?.shelfId)
        timer.logged("c1")
        until { service.timer == null }
        assertNull(shown())
    }

    @Test fun `coming back asks again, and without an answer it stays`() = opened(running()) {
        service.timer = null
        service.before = { throw lost }
        timer.refresh()
        assertEquals("c1", shown()?.shelfId)
        service.before = {}
        timer.refresh()
        assertNull("Stopped on the website", shown())
    }
}
