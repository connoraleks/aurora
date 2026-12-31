package live.bookworms.app.design

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GlowBook
import live.bookworms.app.data.Look
import live.bookworms.app.data.MyTheme
import live.bookworms.app.data.SavedTheme
import live.bookworms.app.data.Worn
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.PageTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AppThemeStoreTest {
    @get:Rule val folder = TemporaryFolder()

    private val rain = SavedTheme(backdrop = "rain", accent = "sky")
    private val books = List(9) { GlowBook("$it", "Book $it") }
    private val service = FakeBackend().apply {
        look = Look("paper", "calm", 60)
        theme = rain
        glow = this@AppThemeStoreTest.books
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }

    /** As when the app is opened again. */
    private fun store() = AppThemeStore(service, copies)

    private fun offline() {
        service.before = { throw BackendError(null, "offline", "") }
    }

    @Test fun `nobody's look is Night with the cover glow in full`() {
        assertEquals(Shown(Look("night", "cover", 100), null, emptyList()), store().shown.value)
    }

    @Test fun `your look is there before anything answers`() = runBlocking {
        store().apply { restore("me"); refresh("me") }
        service.asked.clear()
        val next = store()
        next.restore("me")
        assertEquals(Look("paper", "calm", 60), next.shown.value.look)
        assertEquals("rain", next.shown.value.theme?.backdrop)
        assertEquals(books.take(7), next.shown.value.glow)
        assertEquals(emptyList<String>(), service.asked)
    }

    @Test fun `a theme kept to your page leaves the app as it is`() = runBlocking {
        service.theme = rain.copy(appWide = false)
        val store = store().apply { restore("me"); refresh("me") }
        assertNull(store.shown.value.theme)
        assertEquals(emptyList<GlowBook>(), store.shown.value.glow)
        assertEquals(Look("paper", "calm", 60), store.shown.value.look)
    }

    @Test fun `the app's own look has no books of its own`() = runBlocking {
        service.theme = SavedTheme(backdrop = "glow", accent = "sage")
        val store = store().apply { restore("me"); refresh("me") }
        assertEquals("sage", store.shown.value.theme?.accent)
        assertEquals(emptyList<GlowBook>(), store.shown.value.glow)
        assertFalse(service.asked.any { it.startsWith("glowBooks") })
    }

    @Test fun `what you just saved is worn, and is there the next time`() = runBlocking {
        val store = store().apply { restore("me"); refresh("me") }
        val worn = Worn(PageTheme("sunset", "rose"), book = GlowBook("7", "Book 7"), look = Look("night", "plain", 60))
        store.wear("me", MyTheme(worn, top = books.take(3)))
        assertEquals(Shown(Look("night", "plain", 60), PageTheme("sunset", "rose"), listOf(GlowBook("7", "Book 7")) + books.take(3)), store.shown.value)
        assertEquals(store.shown.value, store().apply { restore("me") }.shown.value)
        // Night or Paper that couldn't be asked stays.
        store.wear("me", MyTheme(worn.copy(appWide = false, look = null)))
        assertEquals(Shown(Look("night", "plain", 60)), store.shown.value)
    }

    @Test fun `without a connection it stays as it was`() = runBlocking {
        val store = store().apply { restore("me"); refresh("me") }
        val before = store.shown.value
        offline()
        store.refresh("me")
        assertEquals(before, store.shown.value)
        assertEquals(before, store().apply { restore("me") }.shown.value)
    }

    @Test fun `when only the books don't come, the rest is new and they stay`() = runBlocking {
        val store = store().apply { restore("me"); refresh("me") }
        service.look = Look("night")
        service.theme = SavedTheme(backdrop = "sunset")
        service.before = { if (it.startsWith("glowBooks")) throw BackendError(500, "", "") }
        store.refresh("me")
        assertEquals("night", store.shown.value.look.theme)
        assertEquals("sunset", store.shown.value.theme?.backdrop)
        assertEquals(books.take(7), store.shown.value.glow)
    }

    @Test fun `somebody else on this phone sees nothing of yours`() = runBlocking {
        val store = store().apply { restore("me"); refresh("me") }
        store.restore("sam")
        assertEquals(Shown(), store.shown.value)
        offline()
        store.refresh("sam")
        assertEquals(Shown(), store.shown.value)
    }

    @Test fun `an answer that comes after you signed out is dropped`() = runBlocking {
        val store = store().apply { restore("me") }
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val loading = launch { store.refresh("me") }
        yield()
        store.clear()
        answer.complete(Unit)
        loading.join()
        assertEquals(Shown(), store.shown.value)
        assertEquals(Shown(), store().apply { restore("me") }.shown.value)
    }

    @Test fun `an older answer never lands over a newer one`() = runBlocking {
        val store = store().apply { restore("me") }
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "look") answer.await() }
        val slow = launch { store.refresh("me") }
        yield()
        service.before = {}
        store.refresh("me")
        service.look = Look("night")
        answer.complete(Unit)
        slow.join()
        assertEquals("paper", store.shown.value.look.theme)
    }
}
