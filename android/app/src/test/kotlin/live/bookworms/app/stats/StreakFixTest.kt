package live.bookworms.app.stats

import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.rules.FixState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

private const val MISSED = "2026-12-24"
private const val FIXED = "2026-12-26"

@RunWith(RobolectricTestRunner::class)
class StreakFixTest {
    @get:Rule val main = MainNow()

    private val service = FakeBackend().apply { stats = someStats }
    private val shelf by lazy { main.kept(ShelfModel(service, copiesHere(), ME, zone = { ZoneId.of("UTC") })) }
    private val notes = Notes()
    private val model by lazy { main.kept(StreakFixModel(service, shelf, notes) { ZoneId.of("Asia/Tokyo") }) }
    private val week get() = checkNotNull(model.now.value.week)
    private fun state(date: String) = week.days.single { it.date == date }.state
    private var came: Outcome? = null
    private val problem get() = (came as? Outcome.Failed)?.words

    /** The page's own scope, which ends when you leave it. */
    private fun tap(date: String): Job = CoroutineScope(Dispatchers.Main).launch {
        came = null
        came = model.turn(week.days.single { it.date == date })
    }

    private fun ask() {
        CoroutineScope(Dispatchers.Main).launch { shelf.askStats() }
    }

    @Before fun comes() {
        ask()
        model
        service.asked.clear()
    }

    @Test fun `a missed day is marked as read, and your numbers come again`() {
        service.after = { if (it.startsWith("fix ")) service.stats = service.stats.copy(streaks = service.stats.streaks.copy(current = 9)) }
        tap(MISSED)
        assertEquals(listOf("fixDay $MISSED Asia/Tokyo", "stats UTC"), service.asked.toList())
        assertEquals(FixState.Fixed to 2, state(MISSED) to week.left)
        assertEquals(9, shelf.stats.value?.streaks?.current)
        assertNull(model.now.value.working)
    }

    @Test fun `a fixed day is taken back`() {
        tap(FIXED)
        assertEquals("unfixDay $FIXED", service.asked.first())
        assertEquals(FixState.Missed to 4, state(FIXED) to week.left)
    }

    @Test fun `one change at a time`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("fixDay")) answer.await() }
        tap(MISSED)
        assertEquals(MISSED, model.now.value.working)
        // Nothing looks fixed before the database said so.
        assertEquals(FixState.Missed, state(MISSED))
        tap(MISSED)
        assertEquals(Outcome.Busy, came)
        tap(FIXED)
        answer.complete(Unit)
        assertEquals(listOf("fixDay $MISSED Asia/Tokyo", "stats UTC"), service.asked.toList())
        assertEquals(FixState.Fixed, state(MISSED))
    }

    @Test fun `a refusal says why, until the next try`() {
        service.before = { if (it.startsWith("fixDay")) throw BackendError(400, "P0001", "no_fixes_left") }
        tap(MISSED)
        assertEquals("You can fix up to 4 days in any 30.", problem)
        assertEquals(FixState.Missed to 3, state(MISSED) to week.left)
        assertNull(model.now.value.working)
        service.before = {}
        tap(MISSED)
        assertNull(problem)
        assertEquals(FixState.Fixed, state(MISSED))
    }

    @Test fun `when the answer was lost, what your numbers say counts`() {
        service.after = { if (it.startsWith("fix ")) throw BackendError(null, "offline", "") }
        tap(MISSED)
        assertEquals(FixState.Fixed, state(MISSED))
        assertNull(problem)
    }

    @Test fun `when nothing got there it says so`() {
        service.before = { throw BackendError(null, "offline", "") }
        tap(MISSED)
        assertEquals("Couldn't fix that day. Try again.", problem)
        assertEquals(FixState.Missed, state(MISSED))
    }

    @Test fun `a day the database fixed shows so, also when your numbers don't come again`() {
        service.before = { if (it.startsWith("stats")) throw BackendError(503, "", "") }
        tap(MISSED)
        assertEquals(FixState.Fixed to 2, state(MISSED) to week.left)
        tap(FIXED)
        assertEquals(listOf(FixState.Fixed, FixState.Missed) to 3, listOf(state(MISSED), state(FIXED)) to week.left)
        assertNull(problem)
        // Once they do come, they count.
        service.before = {}
        service.stats = someStats.copy(yearGoal = null)
        ask()
        assertEquals(FixState.Missed to 3, state(MISSED) to week.left)
    }

    @Test fun `leaving the page doesn't stop it`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("fixDay")) answer.await() }
        val page = tap(MISSED)
        page.cancel()
        // The day is still on its way when you come back.
        assertEquals(MISSED, model.now.value.working)
        answer.complete(Unit)
        assertEquals(listOf("fixDay $MISSED Asia/Tokyo", "stats UTC"), service.asked.toList())
        assertEquals(FixState.Fixed, state(MISSED))
        assertNull(model.now.value.working)
        assertNull(notes.now.value)
    }

    @Test fun `what went wrong after you left is said in a note`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("fixDay")) answer.await() }
        tap(MISSED).cancel()
        answer.completeExceptionally(BackendError(400, "P0001", "too_old"))
        assertEquals("You can fix a day from the past week.", notes.now.value?.text)
        assertEquals(FixState.Missed, state(MISSED))
    }
}
