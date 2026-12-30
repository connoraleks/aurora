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
import live.bookworms.app.library.Old
import live.bookworms.rules.ReaderNumbers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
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
