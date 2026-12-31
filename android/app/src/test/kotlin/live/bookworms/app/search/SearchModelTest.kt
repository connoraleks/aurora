package live.bookworms.app.search

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.FoundComics
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.reader
import live.bookworms.rules.Author
import live.bookworms.rules.BookSeries
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SearchModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply {
        found = { listOf(FoundBook("All of $it")) }
        foundAtOnce = { listOf(FoundBook("Some of $it")) }
        foundAuthors = { listOf(Author("Author of $it")) }
        foundSeries = { listOf(BookSeries("s", "Series of $it", count = 3)) }
        foundComics = { FoundComics(listOf(ComicSeries("1", "Comic of $it", kind = "issue")), emptyList()) }
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private fun model(user: String = ME) = main.kept(SearchModel(service, copies, user))
    private val model by lazy { model() }
    private val now get() = model.found.value
    private val titles get() = now.books.map { it.title }

    private fun until(what: () -> Boolean) = runBlocking { withTimeout(2_000) { while (!what()) delay(5) } }

    @Test fun `books and authors are asked for a moment after you stop typing, series and comics later`() {
        model.look("sag", SearchScope.Top)
        main.after(299)
        assertEquals(emptyList<String>(), service.asked)
        main.after(1)
        assertEquals(setOf("searchBooks sag quick", "searchBooks sag", "searchAuthors sag", "findPeople sag"), service.asked.toSet())
        assertEquals(Looking.Loading to Looking.Loading, now.bookSeriesAre to now.comicsAre)
        main.after(199)
        assertTrue("searchSeries sag" !in service.asked)
        main.after(1)
        assertTrue("searchSeries sag" in service.asked)
        assertEquals(listOf("Series of sag"), now.bookSeries.map { it.name })
        main.after(199)
        assertTrue("searchComics sag" !in service.asked)
        main.after(1)
        assertTrue("searchComics sag" in service.asked)
        assertEquals(listOf("Comic of sag"), now.comics.map { it.name })
        assertEquals(List(4) { Looking.Done }, listOf(now.booksAre, now.authorsAre, now.bookSeriesAre, now.comicsAre))
    }

    @Test fun `people are asked for as books are, from two letters, and again when it failed`() {
        service.people = listOf(reader("ana", "Ana Reyes"))
        service.before = { if (it.startsWith("findPeople")) throw BackendError(null, "offline", "") }
        model.look("an", SearchScope.Top)
        main.after(300)
        assertEquals(Looking.Failed, now.peopleAre)
        service.before = {}
        model.look("an", SearchScope.People)
        main.after(300)
        assertEquals(Looking.Done to listOf("Ana Reyes"), now.peopleAre to now.people.map { it.displayName })
        assertEquals(2, service.asked.count { it == "findPeople an" })
        model.look("ana", SearchScope.Books)
        assertEquals("they still fit", listOf("Ana Reyes"), now.people.map { it.displayName })
        main.after(300)
        assertTrue("findPeople ana" !in service.asked)
    }

    @Test fun `typing on starts over, and only the last words are asked for`() {
        for (words in listOf("sa", "sag", "saga ")) {
            model.look(words, SearchScope.Books)
            main.after(200)
        }
        main.after(200)
        assertEquals(listOf("searchBooks saga quick", "searchBooks saga"), service.asked)
        assertEquals("saga", now.query)
    }

    @Test fun `the quick answer shows until the whole one is there`() {
        val whole = CompletableDeferred<Unit>()
        service.before = { if (it == "searchBooks emma") whole.await() }
        model.look("emma", SearchScope.Books)
        main.after(300)
        assertEquals(listOf("Some of emma"), titles)
        assertEquals(Looking.Loading, now.booksAre)
        whole.complete(Unit)
        assertEquals(listOf("All of emma"), titles)
        assertEquals(Looking.Done, now.booksAre)
    }

    @Test fun `a quick answer that comes late changes nothing`() {
        val quick = CompletableDeferred<Unit>()
        service.before = { if (it == "searchBooks emma quick") quick.await() }
        model.look("emma", SearchScope.Books)
        main.after(300)
        assertEquals(listOf("All of emma"), titles)
        quick.complete(Unit)
        assertEquals(listOf("All of emma"), titles)
    }

    @Test fun `the answer to older words is dropped`() {
        val older = CompletableDeferred<Unit>()
        service.before = { if ("emma" in it) older.await() }
        model.look("emma", SearchScope.Top)
        main.after(700)
        model.look("circe", SearchScope.Top)
        older.complete(Unit)
        main.after(700)
        assertEquals(listOf("All of circe"), titles)
        assertEquals(listOf("Author of circe"), now.authors.map { it.name })
        assertEquals(listOf("Comic of circe"), now.comics.map { it.name })
    }

    @Test fun `books that still fit stay until there are new ones, authors, series and comics don't`() {
        service.found = { listOf(FoundBook("Emmaline"), FoundBook("Emma")) }
        model.look("emma", SearchScope.Top)
        main.after(700)
        val slow = CompletableDeferred<Unit>()
        service.before = { slow.await() }
        model.look("emmal", SearchScope.Top)
        main.after(700)
        assertEquals(listOf("Emmaline"), titles)
        assertEquals(Looking.Loading, now.booksAre)
        assertTrue(now.authors.isEmpty() && now.comics.isEmpty() && now.bookSeries.isEmpty())
    }

    @Test fun `when the catalogs find nothing at once, the old books go`() {
        model.look("emma", SearchScope.Books)
        main.after(300)
        val whole = CompletableDeferred<Unit>()
        service.foundAtOnce = { emptyList() }
        service.before = { if (it == "searchBooks xyz") whole.await() }
        model.look("xyz", SearchScope.Books)
        main.after(300)
        assertTrue(titles.isEmpty())
    }

    @Test fun `one that doesn't answer leaves the rest, and says why`() {
        service.before = { if (it.startsWith("searchComics")) throw BackendError(429, "website", "", forReader = "Comic search is busy. Try again in a minute.") }
        model.look("saga", SearchScope.Top)
        main.after(700)
        assertEquals(listOf("All of saga"), titles)
        assertEquals(Looking.Failed, now.comicsAre)
        assertEquals("Comic search is busy. Try again in a minute.", now.comicsWhy)
        service.before = {}
        model.look("saga", SearchScope.Comics)
        main.after(700)
        assertEquals("Its own page asks again", Looking.Done, now.comicsAre)
        assertEquals(1, service.asked.count { it == "searchBooks saga" })
    }

    @Test fun `series that didn't come are asked for again on their own page only`() {
        service.before = { if (it.startsWith("searchSeries")) throw BackendError(503, "website", "") }
        model.look("dune", SearchScope.Top)
        main.after(700)
        assertEquals(Looking.Failed, now.bookSeriesAre)
        service.before = {}
        model.again()
        main.after(700)
        assertEquals(1, service.asked.count { it == "searchSeries dune" })
        model.look("dune", SearchScope.Series)
        main.after(500)
        assertEquals(listOf("Series of dune") to Looking.Done, now.bookSeries.map { it.name } to now.bookSeriesAre)
    }

    @Test fun `books fail only when the whole answer does`() {
        service.before = { if (it == "searchBooks emma quick") throw BackendError(500, "website", "") }
        model.look("emma", SearchScope.Books)
        main.after(300)
        assertEquals(Looking.Done, now.booksAre)
        service.before = { if (it == "searchBooks circe") throw BackendError(500, "website", "") }
        model.look("circe", SearchScope.Books)
        main.after(300)
        assertEquals(Looking.Failed, now.booksAre)
        service.before = {}
        model.again()
        main.after(300)
        assertEquals(listOf("All of circe"), titles)
    }

    @Test fun `when the whole answer fails, what's known at once is still there`() {
        model.look("emma", SearchScope.Books)
        main.after(300)
        val quick = CompletableDeferred<Unit>()
        service.before = { if (it == "searchBooks circe quick") quick.await() else throw BackendError(503, "website", "") }
        model.look("circe", SearchScope.Books)
        main.after(300)
        quick.complete(Unit)
        assertEquals(listOf("Some of circe"), titles)
        assertEquals(Looking.Failed, now.booksAre)
        service.before = { throw BackendError(503, "website", "") }
        model.look("dune", SearchScope.Books)
        main.after(300)
        assertEquals("Those of older words go", emptyList<String>() to Looking.Failed, titles to now.booksAre)
    }

    @Test fun `each is asked for only where it shows, from as many letters as it takes`() {
        model.look("s", SearchScope.Top)
        main.after(1_000)
        assertEquals(emptyList<String>(), service.asked)
        model.look("sa", SearchScope.Top)
        main.after(1_000)
        assertEquals(listOf("searchBooks sa quick", "searchBooks sa", "findPeople sa"), service.asked)
        model.look("sa", SearchScope.Authors)
        main.after(1_000)
        assertEquals(Looking.Idle, now.authorsAre)
        model.look("sa", SearchScope.Series)
        main.after(1_000)
        assertEquals(Looking.Idle, now.bookSeriesAre)
        model.look("sa", SearchScope.Comics)
        main.after(1_000)
        assertEquals("searchComics sa", service.asked.last())
        model.look("sa", SearchScope.Books)
        main.after(1_000)
        assertEquals("What's known isn't asked again", 4, service.asked.size)
    }

    @Test fun `an empty box shows nothing found`() {
        model.look("emma", SearchScope.Top)
        main.after(700)
        model.look("", SearchScope.Top)
        assertEquals(FoundNow(), now)
    }

    @Test fun `what you looked for is kept on the phone, for you alone`() {
        model.remember("  Emma ")
        model.remember("Circe")
        model.remember("emma")
        assertEquals(listOf("emma", "Circe"), model.recent.value)
        until { File(folder.root, "copies").walk().any { it.isFile && "emma" in it.readText() } }
        val later = model()
        until { later.recent.value.isNotEmpty() }
        assertEquals(listOf("emma", "Circe"), later.recent.value)
        assertEquals(emptyList<String>(), model("somebody-else").recent.value)
        model.forgetRecent()
        assertEquals(emptyList<String>(), model.recent.value)
        until { File(folder.root, "copies").walk().none { it.isFile && "emma" in it.readText() } }
    }
}
