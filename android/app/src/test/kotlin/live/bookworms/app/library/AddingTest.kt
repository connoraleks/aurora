package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Collects
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.usage.Counted
import live.bookworms.rules.ComicIssue
import live.bookworms.rules.ComicSeries
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Screen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AddingTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { books = listOf(row("Circe", "want_to_read", id = "c1")) }
    private val shelf by lazy { main.kept(ShelfModel(service, copiesIn(File(folder.root, "copies")), ME) { 0L }) }
    private val notes = Notes()
    private val actions by lazy { main.kept(BookActions(service, shelf, notes, today = { "2026-12-29" })) }
    private val counted = Counted(Screen.Search)
    private val adding by lazy { main.kept(Adding(service, shelf, actions, counted, today = { "2026-12-29" })) }

    private val piranesi = FoundBook("Piranesi", authors = listOf("Susanna Clarke"), pageCount = 272, openLibraryId = "OL1W")
    private val circe = FoundBook("Circe", bookId = "book-c1")

    private fun opened(work: suspend CoroutineScope.() -> Unit) = runBlocking {
        shelf.load()
        service.asked.clear()
        work()
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private val lost = BackendError(null, "offline", "")

    @Test fun `a book from a catalog gets its place there, and then in your library`() = opened {
        assertEquals(Outcome.Saved, adding.add(piranesi, "want_to_read"))
        assertEquals(listOf("addToCatalog Piranesi", "shelve cat-Piranesi want_to_read 272"), service.asked.take(2))
        assertEquals("want_to_read", shelf.byBook("cat-Piranesi")?.status)
        assertEquals("Its row knows it's yours now", "want_to_read", adding.copy(piranesi)?.status)
        assertNull("Nothing is said about a new one: it shows where it was added", notes.now.value)
    }

    @Test fun `another catalog's answer for the same book knows it's yours too`() = opened {
        adding.add(piranesi.copy(isbn13 = "9781635575637"), "want_to_read")
        assertEquals("want_to_read", adding.copy(piranesi)?.status)
        assertNull(adding.copy(piranesi.copy(openLibraryId = "OL2W")))
        assertEquals("cat-Piranesi", adding.open(piranesi) { })
        assertEquals(1, asked("addToCatalog").size)
    }

    @Test fun `where nothing shows the new book, it's said where it went`() = opened {
        adding.add(piranesi, "finished", tell = true)
        assertEquals("Added to Read", notes.now.value?.text)
    }

    @Test fun `a book the catalog has already isn't added to it again`() = opened {
        adding.add(FoundBook("Emma", bookId = "b9"), "reading")
        assertEquals("shelve b9 reading null", service.asked.first())
    }

    @Test fun `a book that's where you want it stays there, and that's said`() = opened {
        assertEquals(Outcome.Saved, adding.add(circe, "want_to_read"))
        assertEquals("Already in Want to read.", notes.now.value?.text)
        assertEquals(emptyList<String>(), asked("shelve") + asked("setStatus"))
    }

    @Test fun `a book that's somewhere else moves, and can go back`() = opened {
        assertEquals(Outcome.Saved, adding.add(circe, "reading"))
        assertEquals(listOf("setStatus c1 reading"), asked("setStatus"))
        assertEquals("It was in Want to read. Moved it to Reading now.", notes.now.value?.text)
        notes.undo()
        until { shelf.row("c1")?.status == "want_to_read" }
    }

    @Test fun `one that moves to your read books was finished today, without reading time`() = opened {
        adding.add(circe, "finished")
        assertEquals(listOf("finishEarlier c1 2026-12-29"), asked("finishEarlier"))
        assertEquals("finished", shelf.row("c1")?.status)
    }

    @Test fun `a book this phone didn't know you have is found before it's moved`() = opened {
        service.books += row("Emma", "finished", id = "c2")
        adding.add(FoundBook("Emma", bookId = "book-c2"), "reading")
        assertEquals("You'd already read this. Moved it to Reading now for a re-read.", notes.now.value?.text)
        assertEquals("reading", shelf.row("c2")?.status)
    }

    @Test fun `on its way to a shelf a new book is wanted first, and one of yours stays where it is`() = opened {
        val onto = mutableListOf<String>()
        val put: Onto = { onto += it; Outcome.Saved }
        assertEquals(Outcome.Saved, adding.add(piranesi, "want_to_read", onto = put))
        val new = adding.copy(piranesi)
        assertEquals("want_to_read", new?.status)
        service.books = service.books.map { if (it.id == "c1") it.copy(status = "reading") else it }
        shelf.refresh()
        assertEquals(Outcome.Saved, adding.add(circe, "want_to_read", onto = put))
        assertEquals("reading", shelf.byBook("book-c1")?.status)
        assertEquals(listOf(new?.id, "c1"), onto)
        assertNull("The shelf says it", notes.now.value)
    }

    @Test fun `when the shelf doesn't take it, that's said, and the book is yours all the same`() = opened {
        assertEquals(Outcome.Failed("No"), adding.add(piranesi, "want_to_read", onto = { Outcome.Failed("No") }))
        assertEquals("want_to_read", adding.copy(piranesi)?.status)
    }

    @Test fun `two taps ask once`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addToCatalog")) answer.await() }
        val first = async { adding.add(piranesi, "want_to_read") }
        until { adding.busy.value.isNotEmpty() }
        assertEquals(Outcome.Busy, adding.add(piranesi, "want_to_read"))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, first.await())
        assertEquals(1, asked("shelve").size)
        assertTrue(adding.busy.value.isEmpty())
    }

    @Test fun `it goes on when the page that asked goes away`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shelve")) answer.await() }
        val page = async { adding.add(piranesi, "want_to_read") }
        until { asked("shelve").isNotEmpty() }
        page.cancel()
        answer.complete(Unit)
        until { shelf.byBook("cat-Piranesi") != null }
    }

    @Test fun `when it fails after that page went away, a note says so`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = {
            answer.await()
            throw lost
        }
        val saga = ComicSeries("33", "Saga (2012)", kind = "issue")
        val pages = listOf(async { adding.addSeries(saga, "want_to_read") }, async { adding.open(piranesi) { } })
        until { service.asked.size == 2 }
        pages.forEach { it.cancel() }
        answer.complete(Unit)
        until { adding.busy.value.isEmpty() }
        until { notes.now.value != null }
        assertEquals("Couldn't add that series. ${BookActions.OFFLINE}", notes.now.value?.text)
    }

    @Test fun `a book you went away from before it opened isn't spoken of`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = {
            answer.await()
            throw lost
        }
        val page = async { adding.open(piranesi) { } }
        until { service.asked.isNotEmpty() }
        page.cancel()
        answer.complete(Unit)
        until { adding.busy.value.isEmpty() }
        delay(50)
        assertNull(notes.now.value)
    }

    @Test fun `when the answer gets lost your library is read before anything is said`() = opened {
        service.after = { if (it.startsWith("shelve")) throw lost }
        assertEquals(Outcome.Saved, adding.add(piranesi, "want_to_read"))
        assertEquals("want_to_read", adding.copy(piranesi)?.status)
    }

    @Test fun `a book that wasn't added isn't shown, and why is said`() = opened {
        service.before = { if (it.startsWith("shelve")) throw lost }
        assertEquals(Outcome.Failed("Couldn't add Piranesi. ${BookActions.OFFLINE}"), adding.add(piranesi, "want_to_read"))
        assertNull(adding.copy(piranesi))
        service.before = { if (it.startsWith("addToCatalog")) throw BackendError(400, "", "") }
        assertEquals(Outcome.Failed("Couldn't add Beowulf. ${BookActions.OUR_END}"), adding.add(FoundBook("Beowulf"), "reading"))
    }

    @Test fun `looking at a book gives it a place in the catalog and not in your library`() = opened {
        assertEquals("cat-Piranesi", adding.open(piranesi) { error(it) })
        assertNull(adding.copy(piranesi))
        assertEquals("Known from now on", "cat-Piranesi", adding.open(piranesi) { error(it) })
        assertEquals(1, asked("addToCatalog").size)
        service.before = { throw lost }
        val said = mutableListOf<String>()
        assertNull(adding.open(FoundBook("Beowulf"), said::add))
        assertEquals(listOf("Couldn't open Beowulf. ${BookActions.OFFLINE}"), said)
    }

    // Several at once

    private fun dune(n: Int) = FoundBook("Dune $n", authors = listOf("Frank Herbert"), pageCount = 100 + n, openLibraryId = "OL${n}W")

    @Test fun `several books go on Want to read, a few at a time`() = opened {
        val answers = Channel<Unit>()
        var going = 0
        var most = 0
        service.before = {
            if (it.startsWith("shelve")) {
                most = maxOf(most, ++going)
                answers.receive()
                going--
            }
        }
        val all = (1..9).map(::dune)
        val page = async { adding.addAll(all) }
        repeat(9) { answers.send(Unit) }
        assertEquals(Outcome.Saved, page.await())
        assertEquals("At once", 4, most)
        assertEquals(List(9) { "want_to_read" }, all.map { adding.copy(it)?.status })
        assertEquals("Added 9 books to Want to read", notes.now.value?.text)
        assertEquals("Your library is read once, at the end", 1, asked("library").size)
        assertTrue(adding.busy.value.isEmpty())
    }

    @Test fun `one that's yours already stays where it is, and isn't counted`() = opened {
        service.books += row("Emma", "finished", id = "c2") // This phone doesn't know yet.
        adding.addAll(listOf(circe, FoundBook("Emma", bookId = "book-c2"), dune(1)))
        assertEquals("Added 1 book to Want to read", notes.now.value?.text)
        assertEquals(listOf("want_to_read", "finished"), listOf("c1", "c2").map { shelf.row(it)?.status })
        notes.clear()
        adding.addAll(listOf(circe))
        assertEquals("They're all in your library already.", notes.now.value?.text)
    }

    @Test fun `what went in counts when some didn't`() = opened {
        service.before = { if (it == "addToCatalog Dune 2") throw BackendError(500, "", "") }
        assertEquals(Outcome.Saved, adding.addAll((1..3).map(::dune)))
        assertEquals("Added 2 of 3 books to Want to read. Try again for the rest.", notes.now.value?.text)
        assertNull(adding.copy(dune(2)))
    }

    @Test fun `without a connection it doesn't ask for every one`() = opened {
        service.before = { throw lost }
        assertEquals(Outcome.Failed("Couldn't add those books. ${BookActions.OFFLINE}"), adding.addAll((1..40).map(::dune)))
        assertTrue("${asked("addToCatalog").size} asked", asked("addToCatalog").size <= 4)
        assertNull(notes.now.value)
    }

    @Test fun `a lost answer about one of several is looked up`() = opened {
        service.after = { if (it.startsWith("shelve cat-Dune 2")) throw lost }
        assertEquals(Outcome.Saved, adding.addAll((1..2).map(::dune)))
        assertEquals("Added 2 books to Want to read", notes.now.value?.text)
    }

    @Test fun `while they're going in none of them is added twice`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shelve")) answer.await() }
        val page = async { adding.addAll((1..2).map(::dune)) }
        until { adding.busy.value.size == 2 }
        assertEquals(Outcome.Busy, adding.add(dune(1), "reading"))
        assertEquals(Outcome.Busy, adding.addAll((2..3).map(::dune)))
        page.cancel()
        answer.complete(Unit)
        until { notes.now.value != null }
        assertEquals("Added 2 books to Want to read", notes.now.value?.text)
    }

    // Already read

    @Test fun `a book read before is added, finished on its day, with your stars`() = opened {
        assertEquals(Outcome.Saved, adding.alreadyRead(piranesi, "2020-05-01", 9))
        assertEquals(
            listOf("addToCatalog Piranesi", "shelve cat-Piranesi want_to_read 272", "finishEarlier copy-cat-Piranesi 2020-05-01", "saveCopy copy-cat-Piranesi Rating(stars=9)"),
            service.asked.filterNot { it == "library" || it.startsWith("stats") || it == "privateIds" },
        )
        assertEquals(listOf("finished", "2020-05-01", 9), adding.copy(piranesi)?.run { listOf(status, finishedOn, rating) })
    }

    @Test fun `on a day you don't remember, and without stars`() = opened {
        adding.alreadyRead(piranesi, null, null)
        assertEquals(listOf("finishEarlier copy-cat-Piranesi null"), asked("finishEarlier"))
        assertEquals(emptyList<String>(), asked("saveCopy"))
    }

    @Test fun `trying again after half of it was saved does the other half`() = opened {
        service.before = { if (it.startsWith("finishEarlier")) throw BackendError(500, "", "") }
        assertEquals(Outcome.Failed("Couldn't add Piranesi. ${BookActions.OUR_END}"), adding.alreadyRead(piranesi, null, 8))
        assertEquals("It shows as the database has it", "want_to_read", adding.copy(piranesi)?.status)
        service.before = {}
        assertEquals(Outcome.Saved, adding.alreadyRead(piranesi, null, 8))
        assertEquals(listOf("finished", 8), adding.copy(piranesi)?.run { listOf(status, rating) })
    }

    @Test fun `a lost answer about a book read before is looked up`() = opened {
        service.after = { if (it.startsWith("shelve")) throw lost }
        assertEquals(Outcome.Saved, adding.alreadyRead(piranesi, null, null))
        assertEquals("finished", adding.copy(piranesi)?.status)
    }

    // Comics

    private val saga = ComicIssue("7", "33", "Saga (2012)", "12", 12.0, "Saga (2012) #12", kind = "issue")

    @Test fun `an issue goes in like a book`() = opened {
        assertEquals(Outcome.Saved, adding.addIssue(saga, "want_to_read"))
        assertEquals(listOf("addComic 7", "shelve comic-7 want_to_read null"), service.asked.take(2))
        assertEquals("Added to Want to read", notes.now.value?.text)
    }

    @Test fun `a volume whose issues you read says so`() = opened {
        service.collectsAdded = Collects("#7-12", 6, 4)
        adding.addIssue(saga.copy(kind = "collected"), "want_to_read")
        assertEquals("Added. You'd already read 4 of the 6 issues it collects.", notes.now.value?.text)
    }

    @Test fun `the website's own sentence about a comic reaches you`() = opened {
        service.before = { if (it.startsWith("addComic")) throw BackendError(503, "website", "", forReader = "The comic database is busy.") }
        assertEquals(Outcome.Failed("The comic database is busy."), adding.addIssue(saga, "reading"))
    }

    private val run = ComicSeries("33", "Saga (2012)", kind = "issue")

    @Test fun `a whole series goes in at once, and your library has it then`() = opened {
        service.marked = 54
        service.after = { if (it.startsWith("addSeries")) service.books += row("Saga 1", "finished", id = "c7") }
        assertEquals(Outcome.Saved, adding.addSeries(run, "finished", day = "2026-12-01"))
        assertEquals("addSeries 33 finished null 2026-12-01", service.asked.first())
        assertEquals("Marked 54 issues read.", notes.now.value?.text)
        assertEquals("finished", shelf.row("c7")?.status)
    }

    @Test fun `the issues before one of yours`() = opened {
        adding.addSeries(run, "finished", through = 11.0)
        assertEquals("addSeries 33 finished 11.0 null", service.asked.first())
        assertEquals("You'd already read all of those.", notes.now.value?.text)
    }

    @Test fun `a lost answer about a series is a failure, with what did go in`() = opened {
        service.after = {
            if (it.startsWith("addSeries")) {
                service.books += row("Saga 1", "finished", id = "c7")
                throw lost
            }
        }
        assertTrue((adding.addSeries(run, "finished") as Outcome.Failed).words.startsWith("Couldn't add that series."))
        assertEquals("finished", shelf.row("c7")?.status)
    }

    // Counting

    @Test fun `a new book counts, by the page that asked for it`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("shelve")) answer.await() }
        val page = async { adding.add(piranesi, "reading") }
        until { asked("shelve").isNotEmpty() }
        counted.screen = Screen.Stats
        assertEquals("not before it's there", emptyList<String>(), counted.signals)
        answer.complete(Unit)
        page.await()
        assertEquals(listOf("Book.added · reading · search · book"), counted.signals)
        adding.add(piranesi, "finished")
        adding.add(circe, "reading")
        assertEquals("one that moves isn't new", 1, counted.signals.size)
    }

    @Test fun `one that couldn't be added doesn't count, and one whose answer got lost does`() = opened {
        service.before = { if (it.startsWith("shelve")) throw BackendError(500, "", "") }
        adding.add(piranesi, "want_to_read")
        assertEquals(emptyList<String>(), counted.signals)
        service.before = {}
        service.after = { if (it.startsWith("shelve")) throw lost }
        assertEquals(Outcome.Saved, adding.add(piranesi, "want_to_read"))
        assertEquals(listOf("Book.added · want_to_read · search · book"), counted.signals)
    }

    @Test fun `on its way to a shelf it counts too`() = opened {
        counted.screen = Screen.FindABook
        adding.add(piranesi, "want_to_read", onto = { Outcome.Saved })
        adding.add(circe, "want_to_read", onto = { Outcome.Saved })
        assertEquals(listOf("Book.added · want_to_read · search · book"), counted.signals)
    }

    @Test fun `of several at once each new one counts`() = opened {
        counted.screen = Screen.Author
        adding.addAll(listOf(circe, dune(1), dune(2)))
        assertEquals(List(2) { "Book.added · want_to_read · search · book" }, counted.signals)
    }

    @Test fun `a book you read before counts as read`() = opened {
        counted.screen = Screen.Book
        adding.alreadyRead(piranesi, null, null)
        assertEquals(listOf("Book.added · finished · book page · book"), counted.signals)
        adding.alreadyRead(circe, null, null)
        assertEquals(1, counted.signals.size)
    }

    @Test fun `an issue counts as a comic, and a run once`() = opened {
        service.marked = 72
        adding.addIssue(saga, "want_to_read")
        assertEquals(listOf("Book.added · want_to_read · search · comic"), counted.signals)
        adding.addSeries(run, "finished")
        assertEquals("Book.added · finished · series · comic", counted.signals.last())
        assertEquals(2, counted.signals.size)
        service.marked = 0
        adding.addSeries(run, "finished")
        assertEquals("nothing new", 2, counted.signals.size)
    }
}
