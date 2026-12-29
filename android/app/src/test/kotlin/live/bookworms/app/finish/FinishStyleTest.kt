package live.bookworms.app.finish

import java.io.File
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.rules.FinishMoment
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class FinishStyleTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()
    private val service = FakeBackend()
    private val copies by lazy { SavedCopies(File(folder.root, "copies")) }
    private fun opened() = main.kept(FinishStyle(service, copies, ME))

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
}
