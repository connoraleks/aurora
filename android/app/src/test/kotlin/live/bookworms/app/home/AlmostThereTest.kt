package live.bookworms.app.home

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.stamps
import live.bookworms.rules.Trophy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The achievement you're closest to. */
class AlmostThereTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { boards = mapOf(ME to stamps()) }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private fun opened(who: String = ME) = main.kept(AlmostThere(service, copies, who))
    private val asked get() = service.asked.count { it == "trophies $ME" }
    private fun board(vararg all: Trophy) { service.boards = mapOf(ME to all.toList()) }
    private fun one(key: String, value: Double, category: String = "milestones") = Trophy(key, category, listOf(10), value = value)

    @Test fun `the one you're furthest along with, and last time's before it's asked`() = runBlocking {
        val first = opened()
        assertNull(first.now.value)
        first.load()
        assertEquals("page_turner", first.now.value?.key)
        service.before = { throw BackendError(null, "offline", "") }
        val next = opened()
        assertEquals("page_turner", next.now.value?.key)
        assertNull("not someone else's", opened("someone else").now.value)
    }

    @Test fun `none under half, and a surprise stays one`() = runBlocking {
        board(one("critic", 4.9), one("night_owl", 9.0, "hidden"))
        val almost = opened().apply { load() }
        assertNull(almost.now.value)
        board(one("critic", 5.0), one("night_owl", 9.0, "hidden"))
        almost.load()
        assertEquals("critic", almost.now.value?.key)
    }

    @Test fun `one you've earned is gone, from the phone too`() = runBlocking {
        val almost = opened().apply { load() }
        board(one("page_turner", 10.0).copy(levels = listOf(1)))
        almost.load()
        assertNull(almost.now.value)
        assertNull(opened().now.value)
    }

    @Test fun `without an answer it's asked once more, and then stays as it was`() = runBlocking {
        var lost = 1
        service.before = { if (lost-- > 0) throw BackendError(504, "timeout", "") }
        val almost = opened().apply { load() }
        assertEquals("page_turner", almost.now.value?.key)
        assertEquals(2, asked)
        lost = 9
        almost.load()
        assertEquals("page_turner", almost.now.value?.key)
        assertEquals(4, asked)
    }

    @Test fun `an older answer never comes in after a newer one`() = runBlocking {
        val gate = CompletableDeferred<Unit>()
        service.after = { if (asked == 1) gate.await() }
        val almost = opened()
        val first = async { almost.load() }
        while (asked == 0) yield()
        val second = async { almost.load() }
        repeat(5) { yield() }
        assertEquals("one at a time", 1, asked)
        gate.complete(Unit)
        first.await()
        second.await()
        assertEquals(2, asked)
    }
}
