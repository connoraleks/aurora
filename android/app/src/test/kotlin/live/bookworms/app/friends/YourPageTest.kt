package live.bookworms.app.friends

import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.MyPage
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.Favorites
import live.bookworms.rules.FoundBook
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/** Your page as you wrote it, one step saved at a time. */
class YourPageTest {
    @get:Rule val main = MainNow()

    private val emma = SpaceBook("emma", "Emma")
    private val circe = SpaceBook("circe", "Circe")
    private val service = FakeBackend().apply {
        myPage = MyPage("Rereading Emma", "2026-12-30T10:00:00Z", top = listOf(emma, circe), favorites = Favorites(listOf("Jane Austen")))
        profile = profile.copy(genres = listOf("Fantasy"))
        catalog += listOf(emma, circe).associate { it.id to FoundBook(it.title) }
    }
    private val notes = Notes()
    private val your by lazy { main.kept(YourPage(service, notes) { Instant.parse("2026-12-31T12:00:00Z") }) }
    private val sent get() = service.asked.filter { it.startsWith("save") }
    private val offline = BackendError(null, "offline", "")
    private val refused = BackendError(500, "XX000", "no")

    @Test fun `it's nothing until it was asked`() = runBlocking {
        assertNull(your.page.value)
        service.before = { throw offline }
        assertFalse(your.load())
        assertNull(your.page.value)
        service.before = {}
        assertTrue(your.load())
        assertEquals(service.myPage.copy(genres = listOf("Fantasy")), your.page.value)
    }

    @Test fun `a new status starts now, and only that is sent`() = runBlocking {
        your.load()
        assertEquals(Outcome.Saved, your.save { it.copy(status = "  Ch. 32\n of Dune ", pinned = true) })
        assertEquals(listOf("""savePage {"status_text":"Ch. 32 of Dune","status_pinned":true}"""), sent)
        assertEquals("2026-12-31T12:00:00Z", your.page.value?.statusAt)
        assertEquals("Ch. 32 of Dune", your.page.value?.status)
        assertEquals(1, your.saved.value)
        service.asked.clear()
        your.save { it.copy(pinned = false) }
        assertEquals(listOf("""savePage {"status_text":"Ch. 32 of Dune","status_pinned":false}"""), sent)
        your.save { it.copy(status = " ", pinned = true) }
        assertEquals("""savePage {"status_text":null,"status_pinned":false}""", sent.last())
        assertNull(your.page.value?.statusAt)
    }

    @Test fun `a pin alone doesn't start the week again`() = runBlocking {
        your.load()
        your.save { it.copy(pinned = true) }
        assertEquals("2026-12-30T10:00:00Z", your.page.value?.statusAt)
    }

    @Test fun `nothing changed sends nothing`() = runBlocking {
        your.load()
        assertEquals(Outcome.Saved, your.save { it.copy(status = it.status + " ") })
        assertEquals(emptyList<String>(), sent)
        assertEquals(0, your.saved.value)
    }

    @Test fun `what another app wrote its own way stays as it is when something else is saved`() = runBlocking {
        // The iPhone counts an emoji as one, and this is more than 80 the way Android counts.
        service.myPage = service.myPage.copy(status = "A line " + "\uD83D\uDCDA".repeat(40))
        service.profile = service.profile.copy(genres = listOf("Fantasy", " fantasy "))
        your.load()
        assertEquals(Outcome.Saved, your.save { it.copy(favorites = Favorites(listOf("Frank Herbert"))) })
        assertEquals(listOf("""savePage {"favorite_authors":["Frank Herbert"]}"""), sent)
    }

    @Test fun `the Top 8 goes whole, in its order`() = runBlocking {
        your.load()
        assertEquals(Outcome.Saved, your.save { it.copy(top = listOf(circe, emma)) })
        assertEquals(listOf("saveTop circe, emma"), sent)
        assertEquals(listOf(circe, emma), your.page.value?.top)
    }

    @Test fun `the change is made to what your page has by then`() = runBlocking {
        your.load()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) gate.await() }
        val first = async { your.save { it.copy(favorites = it.favorites.copy(series = listOf("Dune"))) } }
        val second = async { your.save { it.copy(favorites = it.favorites.copy(series = it.favorites.series + "Discworld")) } }
        yield()
        gate.complete(Unit)
        first.await()
        second.await()
        assertEquals(listOf("Dune", "Discworld"), service.myPage.favorites.series)
        assertEquals(service.myPage.favorites, your.page.value?.favorites)
    }

    @Test fun `authors saved and genres not, it says which`() = runBlocking {
        your.load()
        service.before = { if (it.startsWith("saveProfile")) throw refused }
        val change = { page: MyPage -> page.copy(favorites = Favorites(listOf("Frank Herbert")), genres = listOf("Horror")) }
        assertEquals(Outcome.Failed("Your authors and series are saved, but your genres aren't. Try again."), your.save(change))
        assertEquals(listOf("Frank Herbert"), your.page.value?.favorites?.authors)
        assertEquals(listOf("Fantasy"), your.page.value?.genres)
        assertEquals(1, your.saved.value)
        service.asked.clear()
        assertEquals("genres alone", Outcome.Failed(BookActions.DIDNT_SAVE), your.save(change))
        service.before = {}
        service.asked.clear()
        assertEquals(Outcome.Saved, your.save(change))
        assertEquals("only what's left", listOf("saveProfile genres=Horror"), sent)
        assertEquals(listOf("Horror"), your.page.value?.genres)
    }

    @Test fun `offline nothing changes, and it says so`() = runBlocking {
        your.load()
        val before = your.page.value
        service.before = { throw offline }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), your.save { it.copy(status = "New") })
        service.before = { throw refused }
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), your.save { it.copy(top = emptyList()) })
        assertEquals(before, your.page.value)
        assertEquals(0, your.saved.value)
    }

    @Test fun `an answer that got lost, though it was saved, is saved`() = runBlocking {
        your.load()
        service.after = { if (it.startsWith("save")) throw offline }
        assertEquals(Outcome.Saved, your.save { it.copy(status = "New", top = listOf(circe), genres = listOf("Horror")) })
        assertEquals("each once", 3, sent.size)
        assertEquals(listOf(circe), your.page.value?.top)
        assertEquals(3, your.saved.value)
    }

    @Test fun `when nobody can say whether it was saved, it's asked before the next`() = runBlocking {
        your.load()
        service.after = { if (it.startsWith("save")) throw offline }
        service.before = { if (it == "myPage" && sent.isNotEmpty()) throw offline }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), your.save { it.copy(top = listOf(circe)) })
        service.after = {}
        // Still nobody to ask.
        assertEquals(Outcome.Failed(BookActions.OFFLINE), your.save { it.copy(top = listOf(emma, circe)) })
        assertEquals(1, sent.size)
        service.before = {}
        assertEquals(Outcome.Saved, your.save { it.copy(top = listOf(emma, circe)) })
        assertEquals(listOf(emma, circe), service.myPage.top)
    }

    @Test fun `what was saved after all is told to whoever shows your page`() = runBlocking {
        your.load()
        service.after = { if (it.startsWith("save")) throw offline }
        service.before = { if (it == "myPage" && sent.isNotEmpty()) throw offline }
        val change = { page: MyPage -> page.copy(top = listOf(circe)) }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), your.save(change))
        assertEquals(0, your.saved.value)
        service.before = {}
        assertEquals(Outcome.Saved, your.save(change))
        assertEquals("once", 1, sent.size)
        assertEquals(1, your.saved.value)
    }
}
