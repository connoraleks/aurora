package live.bookworms.app.stats

import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.THIS_YEAR
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class StatsExtrasTest {
    @get:Rule val main = MainNow()

    private val service = FakeBackend().apply {
        speeds = someSpeeds
        quickest = someQuickest
        teaser = THIS_YEAR.teaser
    }
    private val extras by lazy { main.kept(StatsExtras(service) { ZoneId.of("Asia/Tokyo") }) }

    private fun load() {
        CoroutineScope(Dispatchers.Main).launch { extras.load() }
    }

    @Test fun `your speed, your quickest books and a few of your numbers`() {
        assertNull("not known yet", extras.speeds.value)
        load()
        assertEquals(someSpeeds, extras.speeds.value)
        assertEquals(someQuickest, extras.quickest.value)
        assertEquals(THIS_YEAR.teaser, extras.teaser.value)
        assertEquals(setOf("readingSpeeds all", "quickestReads", "numbersTeaser"), service.asked.toSet())
    }

    @Test fun `they don't wait for each other`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "readingSpeeds all") answer.await() }
        load()
        assertNull(extras.speeds.value)
        assertEquals(someQuickest, extras.quickest.value)
        assertEquals(THIS_YEAR.teaser, extras.teaser.value)
        answer.complete(Unit)
        assertEquals(someSpeeds, extras.speeds.value)
    }

    @Test fun `what doesn't come again stays as it was, and takes nothing with it`() {
        load()
        service.speeds = someSpeeds.take(1)
        service.before = { if (it != "readingSpeeds all") throw BackendError(503, "", "") }
        load()
        assertEquals(someSpeeds.take(1), extras.speeds.value)
        assertEquals(someQuickest, extras.quickest.value)
        assertEquals(THIS_YEAR.teaser, extras.teaser.value)
    }
}
