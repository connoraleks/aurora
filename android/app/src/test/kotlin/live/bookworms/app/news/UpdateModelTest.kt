package live.bookworms.app.news

import java.io.File
import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.AppVersions
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class UpdateModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { newest = AppVersions.Latest("1.1", "0.9", "https://play.example/app") }
    private var now = Instant.parse("2026-12-31T00:00:00Z")
    private fun phone(version: String? = "1.0") = ThisPhone(copiesIn(File(folder.root, "phone")), version, null)
    private fun opened(phone: ThisPhone = phone()) = main.kept(UpdateModel(service, phone) { now })
    private val asked get() = service.asked.count { it == "newestApp" }

    @Test fun `a newer version is told on Home until you say not now, and stays in Settings`() = runBlocking {
        val update = opened()
        update.look()
        assertEquals(NewVersion("1.1", "https://play.example/app"), update.ready.value)
        assertEquals("1.1", update.onHome.value?.version)
        assertFalse(update.tooOld.value)
        update.notNow()
        assertNull(update.onHome.value)
        assertEquals("1.1", update.ready.value?.version)

        val later = opened()
        later.look()
        assertNull(later.onHome.value)
        service.newest = AppVersions.Latest("1.2", "0.9", "https://play.example/app")
        val next = opened()
        next.look()
        assertEquals("1.2", next.onHome.value?.version)
    }

    @Test fun `it's asked at most every half hour, and again after no answer`() = runBlocking {
        val update = opened()
        update.look()
        now = now.plusSeconds(29 * 60)
        update.look()
        assertEquals(1, asked)
        now = now.plusSeconds(60)
        service.before = { throw BackendError(null, "offline", "") }
        update.look()
        assertEquals("What was known stays", "1.1", update.ready.value?.version)
        update.look()
        assertEquals(3, asked)
    }

    @Test fun `leaving the app before the answer came asks again`() = runBlocking {
        service.before = { CompletableDeferred<Unit>().await() }
        val update = opened()
        launch { update.look() }.also { yield() }.cancelAndJoin()
        service.before = {}
        update.look()
        assertEquals("1.1", update.ready.value?.version)
    }

    @Test fun `a copy that's too old can be left until the next look`() = runBlocking {
        service.newest = AppVersions.Latest("1.2", "1.1", "https://play.example/app")
        val update = opened()
        update.look()
        assertTrue(update.tooOld.value)
        update.later()
        assertFalse(update.tooOld.value)
        update.look()
        assertFalse(update.tooOld.value)
        now = now.plusSeconds(31 * 60)
        update.look()
        assertTrue(update.tooOld.value)
    }

    @Test fun `with no release there's nothing to say, and a computer's build isn't told`() = runBlocking {
        val mine = opened(phone(version = null))
        mine.look()
        assertNull(mine.ready.value)
        assertEquals("It needn't ask", 0, asked)
        service.newest = null
        val update = opened()
        update.look()
        assertNull(update.ready.value)
    }
}
