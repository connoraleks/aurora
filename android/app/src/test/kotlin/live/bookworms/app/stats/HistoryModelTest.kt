package live.bookworms.app.stats

import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesHere
import live.bookworms.app.library.Notes
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class HistoryModelTest {
    @get:Rule val main = MainNow()

    private val service = FakeBackend().apply {
        months = someMonths
        books = listOf(row("Piranesi", id = "id-Piranesi"), row("Emma", id = "id-Emma"), row("Fog", id = "id-Fog"))
    }
    private val shelf by lazy { main.kept(ShelfModel(service, copiesHere(), ME)) }
    private val notes = Notes()
    private val actions by lazy { main.kept(BookActions(service, shelf, notes)) }
    private var today = "2026-12-29"
    private fun model(day: String? = null) = main.kept(HistoryModel(service, shelf, actions, day, { ZoneId.of("Asia/Tokyo") }, { today }))
    private val asked get() = service.asked.filter { it.startsWith("history") }
    private val HistoryModel.shown get() = now.value
    private fun HistoryModel.ids() = shown.day?.books.orEmpty().flatMap { it.entries }.map { it.id }

    /** What was asked for waits here until the test answers it. */
    private fun holds(what: String): CompletableDeferred<Unit> = CompletableDeferred<Unit>().also { answer ->
        val was = service.before
        service.before = { if (it == what) answer.await() else was(it) }
    }

    private fun shelfLoads() {
        CoroutineScope(Dispatchers.Main).launch { shelf.refresh() }
    }

    @Before fun loads() {
        shelfLoads()
        service.asked.clear()
    }

    @Test fun `it opens on today, and has the month before ready`() {
        val model = model()
        assertEquals(listOf("history 2026-12", "history 2026-11"), asked)
        assertEquals("2026-12" to "2026-12-29", model.shown.month to model.shown.picked)
        assertEquals(listOf(37L), model.ids())
        assertEquals("2026-11" to null, model.shown.before to model.shown.after)
        assertTrue(model.shown.atToday)
    }

    @Test fun `it opens on the day it was asked for`() {
        val model = model("2026-11-20")
        assertEquals("2026-11" to "2026-11-20", model.shown.month to model.shown.picked)
        assertEquals(listOf("history 2026-11", "history 2026-10"), asked)
        assertFalse(model.shown.atToday)
    }

    @Test fun `a day to come, or none at all, opens today`() {
        for (day in listOf("2026-12-30", "2027-02-01", "soon", "")) assertEquals(day, "2026-12-29", model(day).shown.picked)
    }

    @Test fun `another month opens on its last day with reading, and the arrows end at the first`() {
        val model = model()
        model.show("2026-11")
        assertEquals("2026-11-20", model.shown.picked)
        model.show("2026-10")
        assertEquals("2026-10-05", model.shown.picked)
        assertEquals(null to "2026-11", model.shown.before to model.shown.after)
        model.toToday()
        assertEquals("2026-12-29", model.shown.picked)
        assertEquals("each month once", listOf("history 2026-12", "history 2026-11", "history 2026-10"), asked)
    }

    @Test fun `a picked day stays, and a day to come can't be`() {
        val model = model()
        model.pick("2026-12-28")
        assertEquals("2026-12-28", model.shown.picked)
        assertEquals(listOf(36L, 35L, 34L, 33L, 32L), model.ids())
        model.pick("2026-12-31")
        assertEquals("2026-12-29", model.shown.picked)
    }

    // Turning months quickly, and answers that come late

    @Test fun `an answer for a month you've left stays with that month`() {
        val november = holds("history 2026-11")
        val model = model()
        model.show("2026-11")
        assertNull(model.shown.history)
        assertFalse(model.shown.failed)
        model.show("2026-10")
        assertEquals(listOf(11L), model.ids())
        november.complete(Unit)
        assertEquals("2026-10" to "2026-10-05", model.shown.month to model.shown.picked)
        model.show("2026-11")
        assertEquals(listOf(21L), model.ids())
        assertEquals("asked once, however often it was turned to", 1, asked.count { it.endsWith("11") })
    }

    @Test fun `an entry deleted while its month loads doesn't come back with it`() {
        val model = model("2026-12-28")
        val answer = holds("history 2026-12")
        val old = service.months
        shelfLoads()
        model.delete("id-Emma", 32)
        assertEquals(listOf(36L, 35L, 34L, 33L), model.ids())
        service.months = old
        answer.complete(Unit)
        assertEquals(listOf(36L, 35L, 34L, 33L), model.ids())
    }

    @Test fun `once something is logged every month is asked for again`() {
        val model = model()
        service.asked.clear()
        service.months = service.months + ("2026-12" to service.months.getValue("2026-12").copy(readingDays = "5 reading days"))
        val answer = holds("history 2026-12")
        shelfLoads()
        assertEquals("what was there stays meanwhile", "4 reading days", model.shown.history?.readingDays)
        answer.complete(Unit)
        assertEquals("5 reading days", model.shown.history?.readingDays)
        assertEquals(listOf("history 2026-12", "history 2026-11"), asked)
    }

    @Test fun `an answer from before something was logged doesn't take the place of the one after`() {
        val old = CompletableDeferred<Unit>()
        service.before = { if (it == "history 2026-12") old.await() }
        val model = model()
        service.before = {}
        val before = service.months
        service.months = before + ("2026-12" to before.getValue("2026-12").copy(readingDays = "5 reading days"))
        shelfLoads()
        assertEquals("5 reading days", model.shown.history?.readingDays)
        service.months = before
        old.complete(Unit)
        assertEquals("5 reading days", model.shown.history?.readingDays)
    }

    // When the answer doesn't come

    @Test fun `a month that couldn't be loaded says so, until it's asked for again`() {
        service.before = { if (it.startsWith("history")) throw BackendError(null, "offline", "") }
        val model = model()
        assertTrue(model.shown.failed)
        assertEquals("2026-12-29", model.shown.picked)
        assertEquals("nothing is known of what's before it", null, model.shown.before)
        service.before = {}
        val answer = holds("history 2026-12")
        model.retry()
        assertFalse(model.shown.failed)
        answer.complete(Unit)
        assertEquals(listOf(37L), model.ids())
        assertFalse(model.shown.failed)
    }

    @Test fun `asking again keeps the day you came for`() {
        service.before = { if (it.startsWith("history")) throw BackendError(null, "offline", "") }
        val model = model("2026-12-24")
        assertTrue(model.shown.failed)
        service.before = {}
        model.retry()
        assertFalse(model.shown.failed)
        assertEquals("2026-12-24", model.shown.picked)
    }

    @Test fun `a month you have stays when it can't be asked for again`() {
        val model = model()
        service.before = { if (it.startsWith("history")) throw BackendError(503, "", "") }
        shelfLoads()
        assertFalse(model.shown.failed)
        assertEquals(listOf(37L), model.ids())
    }

    @Test fun `one that failed ahead is asked for once you turn to it`() {
        service.before = { if (it == "history 2026-11") throw BackendError(503, "", "") }
        val model = model()
        assertFalse(model.shown.failed)
        service.before = {}
        model.show("2026-11")
        assertEquals(listOf(21L), model.ids())
    }

    // Taking an entry off

    @Test fun `a deleted entry is gone at once, and your books and the month come again`() {
        val model = model()
        val answer = holds("deleteLog 37")
        model.delete("id-Piranesi", 37)
        assertEquals(emptyList<Long>(), model.ids())
        service.asked.clear()
        answer.complete(Unit)
        assertTrue("library" in service.asked.joinToString())
        assertEquals(listOf("history 2026-12", "history 2026-11"), asked)
        assertNull(model.shown.day)
        assertNull(model.shown.problem)
    }

    @Test fun `one that wasn't deleted comes back, and it says so`() {
        val model = model()
        service.before = { if (it.startsWith("deleteLog")) throw BackendError(500, "x", "No") }
        model.delete("id-Piranesi", 37)
        assertEquals(listOf(37L), model.ids())
        assertEquals("That didn't save. Try again.", model.shown.problem)
        model.told()
        assertNull(model.shown.problem)
        service.before = {}
        model.delete("id-Piranesi", 37)
        assertEquals(emptyList<Long>(), model.ids())
        assertNull(model.shown.problem)
    }

    @Test fun `when the answer to a delete was lost, your history knows`() {
        val model = model()
        service.after = { if (it == "deleteLog") throw BackendError(null, "offline", "") }
        model.delete("id-Piranesi", 37)
        assertEquals(emptyList<Long>(), model.ids())
        assertNull(model.shown.problem)
    }

    @Test fun `offline, it comes back in the month it was in`() {
        val model = model()
        service.before = { throw BackendError(null, "offline", "") }
        model.delete("id-Piranesi", 37)
        assertEquals(listOf(37L), model.ids())
        assertNotNull(model.shown.problem)
    }

    @Test fun `a tap twice deletes once`() {
        val model = model()
        val answer = holds("deleteLog 37")
        repeat(2) { model.delete("id-Piranesi", 37) }
        answer.complete(Unit)
        assertEquals(1, service.asked.count { it == "deleteLog 37" })
    }

    // Midnight, and a clock that isn't the database's

    @Test fun `today is what the database says`() {
        today = "2027-01-01"
        val model = model()
        assertEquals("2026-12" to "2026-12-29", model.shown.month to model.shown.picked)
        assertEquals(null, model.shown.after)
        assertTrue(model.shown.atToday)
    }

    @Test fun `past midnight today moves on with it, and a picked day stays`() {
        val here = model()
        val there = model()
        there.pick("2026-12-28")
        service.today = "2027-01-01"
        service.months = service.months.mapValues { it.value.copy(today = "2027-01-01") }
        shelfLoads()
        assertEquals("2027-01" to "2027-01-01", here.shown.month to here.shown.picked)
        assertEquals("2026-12-28", there.shown.picked)
        assertEquals("2027-01", there.shown.after)
    }
}
