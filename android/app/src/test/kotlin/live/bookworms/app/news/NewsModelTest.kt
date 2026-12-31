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
import live.bookworms.app.data.WhatsNew
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.NewsItem
import live.bookworms.rules.NewsRelease
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class NewsModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private fun release(day: String, title: String) = NewsRelease(day, "${day}T12:00:00Z", listOf(NewsItem(title, "How.")))
    private val service = FakeBackend().apply { news = WhatsNew(listOf(release("2026-12-29", "Search"), release("2026-12-20", "Tags")), "2026-12-01T00:00:00Z") }
    private val offline = BackendError(null, "offline", "")
    private fun phone(builtAt: String? = null) = ThisPhone(copiesIn(File(folder.root, "phone")), "1.0", builtAt?.let(Instant::parse))
    private fun opened(phone: ThisPhone = phone()) = main.kept(NewsModel(service, phone) { Instant.parse("2026-12-31T00:00:00Z") })
    private val NewsModel.told get() = telling.value?.items?.map { it.title }

    @Test fun `an update is told once on this phone`() = runBlocking {
        val news = opened()
        news.look()
        assertNull("It waits for a quiet moment", news.telling.value)
        news.tell()
        assertEquals(listOf("Search", "Tags"), news.told)
        news.close()
        assertNull(news.telling.value)
        news.look()
        news.tell()
        assertNull(news.telling.value)
        assertEquals("Asked once for as long as the app is open", 1, service.asked.count { it == "news" })

        val later = opened()
        later.look()
        later.tell()
        assertNull(later.telling.value)
        service.news = service.news.copy(releases = service.news.releases + release("2026-12-30", "Goals"))
        val next = opened()
        next.look()
        next.tell()
        assertEquals(listOf("Goals"), next.told)
    }

    @Test fun `without an answer nothing is told or forgotten, and it's asked again`() = runBlocking {
        service.before = { throw offline }
        val news = opened()
        news.look()
        news.tell()
        assertNull(news.telling.value)
        service.before = {}
        news.look()
        news.tell()
        assertEquals(listOf("Search", "Tags"), news.told)
    }

    @Test fun `two looks at once ask once`() = runBlocking {
        val gate = CompletableDeferred<Unit>()
        service.before = { gate.await() }
        val news = opened()
        val first = launch { news.look() }
        val second = launch { news.look() }
        gate.complete(Unit)
        first.join()
        second.join()
        assertEquals(1, service.asked.count { it == "news" })
    }

    @Test fun `leaving the app before the answer came asks again`() = runBlocking {
        service.before = { CompletableDeferred<Unit>().await() }
        val news = opened()
        launch { news.look() }.also { yield() }.cancelAndJoin()
        service.before = {}
        news.look()
        news.tell()
        assertEquals(listOf("Search", "Tags"), news.told)
    }

    @Test fun `somebody new isn't told what was there before`() = runBlocking {
        service.news = service.news.copy(joinedAt = "2026-12-30T00:00:00Z")
        val news = opened()
        news.look()
        news.tell()
        assertNull(news.telling.value)
    }

    @Test fun `only what this build has is told and listed`() = runBlocking {
        val news = opened(phone("2026-12-21T00:00:00Z"))
        news.look()
        news.tell()
        assertEquals(listOf("Tags"), news.told)
        news.load()
        assertEquals(listOf("December 20, 2026"), (news.list.value as NewsList.Days).days.map { it.label })
    }

    @Test fun `who read the list isn't told again`() = runBlocking {
        val reads = opened()
        reads.load()
        assertEquals(listOf("December 29, 2026", "December 20, 2026"), (reads.list.value as NewsList.Days).days.map { it.label })
        val news = opened()
        news.look()
        news.tell()
        assertNull(news.telling.value)
    }

    @Test fun `what waits isn't told anymore once the list was read`() = runBlocking {
        val news = opened()
        news.look()
        news.load()
        news.tell()
        assertNull(news.telling.value)
    }

    @Test fun `a list that can't be loaded says so, and can be asked for again`() = runBlocking {
        service.before = { throw offline }
        val news = opened()
        assertEquals(NewsList.Loading, news.list.value)
        news.load()
        assertEquals(NewsList.Failed, news.list.value)
        service.before = {}
        news.load()
        assertEquals(2, (news.list.value as NewsList.Days).days.size)
        // What's there stays while it's asked for again.
        service.before = { throw offline }
        news.load()
        assertEquals(2, (news.list.value as NewsList.Days).days.size)
    }
}
