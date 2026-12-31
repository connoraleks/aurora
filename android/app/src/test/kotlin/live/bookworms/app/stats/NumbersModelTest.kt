package live.bookworms.app.stats

import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.MainNow
import live.bookworms.app.data.ALL_TIME
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.THIS_YEAR
import live.bookworms.app.friends.NumbersReader
import live.bookworms.app.library.Old
import live.bookworms.rules.ReaderNumbers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class NumbersModelTest {
    @get:Rule val main = MainNow()

    private val service = FakeBackend()
    private val model by lazy { main.kept(NumbersModel(service) { ZoneId.of("Asia/Tokyo") }) }
    private fun page(scope: String?) = model.now.value.page(scope)
    private fun lost(scope: String?) = model.now.value.lost(scope)

    /** Null while it's on its way. */
    private fun load(scope: String?): Boolean? {
        var came: Boolean? = null
        CoroutineScope(Dispatchers.Main).launch { came = model.load(scope) }
        return came
    }

    private fun ReaderNumbers.with(books: Int) = copy(numbers = numbers.copy(all = numbers.all.copy(books = books)))

    @Test fun `an answer is kept under what was asked, and under the year it's about`() {
        assertNull(page(null))
        assertEquals(true, load(null))
        assertEquals(THIS_YEAR, page(null))
        assertEquals(THIS_YEAR, page("2026"))
        assertNull(page("all"))
        load("all")
        assertEquals(ALL_TIME, page("all"))
        assertEquals(listOf("numbers latest", "numbers all"), service.asked)
    }

    @Test fun `a book rated in a year's list counts on the page that asked for no year`() {
        load(null)
        val fresh = THIS_YEAR.with(books = 28)
        service.numbers = mapOf(null to fresh, "2026" to fresh)
        load("2026")
        assertEquals(28, page(null)?.numbers?.all?.books)
    }

    @Test fun `a year whose last book is gone is answered with the latest`() {
        load("2019")
        assertEquals(THIS_YEAR, page("2019"))
        assertEquals(THIS_YEAR, page("2026"))
    }

    @Test fun `somebody else's are asked for them and kept apart from yours`() {
        load(null)
        val ana = model.of(NumbersReader("ana", "Ana"))
        assertNull(ana.now.value.page(null))
        CoroutineScope(Dispatchers.Main).launch { ana.load("all") }
        assertEquals(listOf("numbers latest", "numbers all of ana"), service.asked)
        assertNull(page("all"))
        assertSame("the books behind a number open at once", ana, model.of(NumbersReader("ana", "Ana")))
        assertNotSame(ana, model.of(NumbersReader("leo", "Leo")))
        assertSame(model, model.of(null))
    }

    @Test fun `what somebody stopped sharing goes, and what only didn't come stays`() {
        val ana = model.of(NumbersReader("ana", "Ana"))
        val ask = { CoroutineScope(Dispatchers.Main).launch { ana.load(null) } }
        ask()
        service.before = { throw BackendError(503, "", "") }
        ask()
        assertEquals(THIS_YEAR, ana.now.value.page(null))
        service.before = { throw BackendError(404, "not_found", "") }
        ask()
        assertNull(ana.now.value.page(null))
        assertNull(ana.now.value.page("2026"))
        assertTrue(ana.now.value.hidden)
        service.before = {}
        ask()
        assertFalse("they share it again", ana.now.value.hidden)
        assertEquals(THIS_YEAR, ana.now.value.page(null))
    }

    @Test fun `somebody you blocked isn't remembered`() {
        val ana = model.of(NumbersReader("ana", "Ana"))
        CoroutineScope(Dispatchers.Main).launch { ana.load(null) }
        model.forget("leo")
        assertSame(ana, model.of(NumbersReader("ana", "Ana")))
        model.forget("ana")
        assertNull(model.of(NumbersReader("ana", "Ana")).now.value.page(null))
    }

    @Test fun `one that didn't come says why, and leaves what was there`() {
        load(null)
        service.before = { throw BackendError(null, "offline", "") }
        assertEquals(false, load(null))
        assertEquals(THIS_YEAR, page(null))
        assertEquals(Old.Offline, lost(null))
        service.before = { throw BackendError(503, "", "") }
        assertEquals(false, load("2025"))
        assertNull(page("2025"))
        assertEquals(Old.Failed, lost("2025"))
        service.before = {}
        load("2026")
        assertNull("the latest came again under its own year", lost(null))
    }
}
