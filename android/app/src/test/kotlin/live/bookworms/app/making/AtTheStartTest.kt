package live.bookworms.app.making

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.before
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What the app may open by itself as it starts. */
class AtTheStartTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { madeItYours = false }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private var clock = 0L
    private fun started(who: String = ME) = main.kept(AtTheStart(service, copies, who) { clock })
    private fun times(question: String) = service.asked.count { it == question }

    @Test fun `it's due until it was open once, and What's new waits for the next start`() = runBlocking {
        val first = started()
        assertEquals("nothing on a guess", Start.Asking, first.opens.value)
        first.look()
        assertEquals(Start.Walkthrough, first.opens.value)
        first.opened()
        assertEquals(Start.Nothing, first.opens.value)
        assertTrue(service.madeItYours)
        first.look()
        assertEquals(Start.Nothing, first.opens.value)
        val next = started()
        next.look()
        assertEquals(Start.News, next.opens.value)
        assertEquals("this phone knows", 1, times("hadMakeItYours"))
        assertEquals(1, times("sawMakeItYours"))
    }

    @Test fun `had on another phone, it stays away and isn't asked for again`() = runBlocking {
        service.madeItYours = true
        started().let {
            it.look()
            assertEquals(Start.News, it.opens.value)
        }
        started().look()
        assertEquals(1, times("hadMakeItYours"))
        assertEquals(0, times("sawMakeItYours"))
    }

    @Test fun `without an answer nothing opens, and it's asked again when you come back`() = runBlocking {
        service.before = { throw BackendError(null, "offline", "") }
        val start = started()
        start.look()
        assertEquals(Start.Asking, start.opens.value)
        service.before = {}
        start.look()
        assertEquals(Start.Walkthrough, start.opens.value)
    }

    @Test fun `leaving before the answer came asks again`() = runBlocking {
        service.before = { CompletableDeferred<Unit>().await() }
        val start = started()
        launch { start.look() }.also { yield() }.cancelAndJoin()
        service.before = {}
        start.look()
        assertEquals(Start.Walkthrough, start.opens.value)
    }

    @Test fun `an answer after more than six seconds is too late for this start`() = runBlocking {
        service.before = { clock += 6_001 }
        val start = started()
        start.look()
        assertEquals(Start.Nothing, start.opens.value)
        assertFalse(service.madeItYours)
        service.before = { clock += 6_000 }
        started().run {
            look()
            assertEquals(Start.Walkthrough, opens.value)
        }
    }

    @Test fun `when something else has the screen it's for the next start`() = runBlocking {
        val start = started()
        start.look()
        start.pass()
        assertEquals(Start.Nothing, start.opens.value)
        start.look()
        assertEquals(Start.Nothing, start.opens.value)
        assertFalse(service.madeItYours)
    }

    @Test fun `opened from Settings before the answer came, it doesn't come once more`() = runBlocking {
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "hadMakeItYours") slow.await() }
        val start = started()
        val asking = launch { start.look() }
        yield()
        start.opened()
        slow.complete(Unit)
        asking.join()
        assertEquals(Start.Nothing, start.opens.value)
    }

    @Test fun `opened without a connection, the account hears of it at the next start`() = runBlocking {
        service.before = { if (it == "sawMakeItYours") throw BackendError(null, "offline", "") }
        started().run {
            look()
            opened()
        }
        assertFalse(service.madeItYours)
        service.before = {}
        val next = started()
        next.look()
        assertEquals(Start.News, next.opens.value)
        assertTrue(service.madeItYours)
        started().look()
        assertEquals("told once", 2, times("sawMakeItYours"))
    }

    @Test fun `somebody else on this phone has their own`() = runBlocking {
        started().run {
            look()
            opened()
        }
        service.madeItYours = false
        started("somebody").run {
            look()
            assertEquals(Start.Walkthrough, opens.value)
        }
    }
}
