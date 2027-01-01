package live.bookworms.app.discover

import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.clubs.OpenVotes
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Taste
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.rules.Dismissal
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.SuggestionRow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SuggestionsTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private fun pick(name: String, status: String? = null) = Suggestion(name, status?.let { "book-$name" }, FoundBook(name, authors = listOf("Ana Writer"), openLibraryId = name, pageCount = 320), "Because", onShelf = status == "want_to_read", shelf = status)
    private val service = FakeBackend().apply {
        books = listOf(row("Wanted", "want_to_read", id = "Wanted"))
        rows = listOf(SuggestionRow("picked", "Picked for you", items = listOf(pick("A"), pick("B"), pick("Wanted", "want_to_read"))), SuggestionRow("friends", "Friends loved", items = listOf(pick("B"), pick("C"))), SuggestionRow("one", "One", items = listOf(pick("A"))))
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME) { 0L }) }
    private val notes = Notes()
    private val adding by lazy { main.kept(Adding(service, shelf, main.kept(BookActions(service, shelf, notes, today = { "2026-12-29" })), today = { "2026-12-29" })) }
    private val dismissals by lazy { main.kept(Dismissals(service, notes)) }
    private val votes by lazy { main.kept(OpenVotes(service, adding, ME, notes)) }
    private val parts by lazy { SuggestionParts(shelf, adding, dismissals, main.kept(Tastes(service, notes)), SeenSuggestions(copies, ME), notes, votes) }
    private var minutes = 0L
    private fun discover(genre: String? = null) = main.kept(DiscoverModel(service, parts, genre) { minutes * 60_000 })
    private val model by lazy { discover() }
    private val list get() = model.list
    private val shown get() = list.now.value.rows.orEmpty().associate { row -> row.id to row.items.map { it.key } }
    private fun one(key: String) = list.now.value.rows.orEmpty().flatMap { it.items }.first { it.key == key }
    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun opened(work: suspend CoroutineScope.() -> Unit) = runBlocking {
        shelf.load()
        model.shown()
        until { list.now.value.rows != null }
        work()
    }
    private val everything = mapOf("picked" to listOf("A", "B", "Wanted"), "friends" to listOf("B", "C"), "one" to listOf("A"))

    @Test fun `it asks once, and again when it's an hour old`() = opened {
        assertEquals(everything, shown)
        model.shown()
        assertEquals(1, service.asked.count { it == "discover" })
        minutes = 61
        model.shown()
        until { service.asked.count { it == "discover" } == 2 }
        assertEquals("What's there stays till the answer", everything, shown)
    }

    @Test fun `what didn't load is said, unless there's something to show`() = runBlocking {
        service.before = { if (it == "discover") throw BackendError(500, "", "") }
        model.shown()
        until { list.now.value.failed }
        service.before = {}
        model.shown()
        until { list.now.value.rows != null }
        assertFalse(list.now.value.failed)
        service.before = { if (it == "discover") throw BackendError(500, "", "") }
        list.load().join()
        assertFalse(list.now.value.failed)
        assertEquals(everything, shown)
    }

    @Test fun `a book turned down leaves every row at once, and Undo puts it back where it was`() = opened {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("dismiss")) held.await() }
        val answer = async(start = CoroutineStart.UNDISPATCHED) { list.dismiss(one("A"), Dismissal.TooLong) }
        assertEquals("A row with nothing left goes too", mapOf("picked" to listOf("B", "Wanted"), "friends" to listOf("B", "C")), shown)
        held.complete(Unit)
        assertEquals(Outcome.Saved, answer.await())
        assertEquals("Under 320 pages from now on.", notes.now.value?.text)
        list.dismiss(one("B"), Dismissal.NotInterested)
        assertEquals(listOf("C"), shown["friends"])
        notes.undo()
        until { shown["friends"] == listOf("B", "C") }
        assertEquals(listOf("B", "Wanted"), shown["picked"])
        assertEquals(mapOf("A" to Dismissal.TooLong), service.dismissed.toMap())
    }

    @Test fun `turned down without being saved, it comes back`() = opened {
        service.before = { if (it.startsWith("dismiss")) throw BackendError(null, "offline", "") }
        assertEquals(Outcome.Failed("Couldn't save. ${BookActions.OFFLINE}"), list.dismiss(one("A"), Dismissal.NotNow))
        assertEquals(everything, shown)
        assertNull(notes.now.value)
    }

    @Test fun `and it says so when the page has gone`() = opened {
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("dismiss")) {
                answer.await()
                throw BackendError(null, "offline", "")
            }
        }
        val page = async { list.dismiss(one("A"), Dismissal.NotNow) }
        until { service.asked.any { it.startsWith("dismiss") } }
        page.cancel()
        answer.complete(Unit)
        until { notes.now.value != null }
        assertEquals("Couldn't save. ${BookActions.OFFLINE}", notes.now.value?.text)
    }

    @Test fun `a suggestion's own page count goes along when its book has none`() = opened {
        adding.add(Suggestion("K", null, FoundBook("Kelp"), "Because", pages = 210).found, "want_to_read")
        assertTrue("shelve cat-Kelp want_to_read 210" in service.asked)
    }

    @Test fun `an Undo that didn't get through says so`() = opened {
        list.dismiss(one("A"), Dismissal.NotNow)
        service.before = { if (it.startsWith("bringBack")) throw BackendError(null, "offline", "") }
        notes.undo()
        until { notes.now.value != null }
        assertEquals("Couldn't bring it back. ${BookActions.OFFLINE}", notes.now.value?.text)
        assertEquals(listOf("B", "Wanted"), shown["picked"])
    }

    @Test fun `Home's three are new to you, and Discover still marks them as new`() = opened {
        service.quickRows = listOf(SuggestionRow("picked", "Picked for you", items = listOf(pick("Wanted", "want_to_read"), pick("New one"), pick("B"))), SuggestionRow("friends", "Friends loved", items = listOf(pick("New one"), pick("C"), pick("D"))))
        val next = main.kept(NextReadModel(service, parts) { 0L })
        next.list.shown()
        until { next.list.now.value.rows != null }
        assertEquals(listOf("New one", "B", "C"), next.list.now.value.rows.orEmpty().single().items.map { it.key })
        service.rows = service.quickRows
        list.load().join()
        until { list.now.value.fresh.isNotEmpty() }
        assertEquals(setOf("New one", "D"), list.now.value.fresh)
    }

    @Test fun `one you want stays where it is, marked`() = opened {
        assertEquals(Outcome.Saved, list.want(one("B")))
        assertEquals(everything, shown)
        assertTrue("B" in list.now.value.added)
        assertEquals("want_to_read", list.now.value.standing["B"])
        assertEquals("want_to_read", list.now.value.standing["Wanted"])
        assertNull(list.now.value.standing["A"])
    }

    @Test fun `one you start or have read leaves`() = opened {
        assertEquals(Outcome.Saved, list.start(one("Wanted")))
        assertEquals("It was in Want to read. Moved it to Reading now.", notes.now.value?.text)
        assertEquals(listOf("A", "B"), shown["picked"])
        notes.undo()
        until { shown["picked"] == everything["picked"] }
        assertEquals(Outcome.Saved, list.read(one("B"), 8))
        assertEquals("Added B to your read books.", notes.now.value?.text)
        assertEquals(listOf("C"), shown["friends"])
        assertEquals(8, shelf.byBook("cat-B")?.rating)
    }

    @Test fun `an award's list stays whole and says where you have it`() = opened {
        service.rows = listOf(SuggestionRow("year", "2026", items = listOf(pick("Wanted", "want_to_read").copy(whole = true), pick("A").copy(whole = true))))
        list.load().join()
        until { "year" in shown }
        list.start(one("Wanted"))
        assertEquals(listOf("Wanted", "A"), shown["year"])
        assertEquals("reading", list.now.value.standing["Wanted"])
        assertEquals(emptySet<String>(), list.now.value.fresh)
    }

    @Test fun `what this phone hasn't shown before is new, but nothing is the first time`() = opened {
        assertEquals(emptySet<String>(), list.now.value.fresh)
        service.rows = service.rows + SuggestionRow("more", "More", items = listOf(pick("D"), pick("A")))
        list.load().join()
        until { list.now.value.fresh == setOf("D") }
        list.load().join()
        until { list.now.value.fresh.isEmpty() }
    }

    @Test fun `a genre or a length asks anew`() = opened {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it == "discover horror") held.await() }
        model.narrow(genre = "horror", length = null)
        // Not the old ones under a new heading.
        until { list.now.value.rows == null }
        held.complete(Unit)
        until { list.now.value.rows != null }
        model.narrow(genre = "horror", length = "short")
        until { "discover horror short" in service.asked }
        assertTrue("discover horror" in service.asked)
        assertEquals("horror" to "short", model.filter.value)
    }

    @Test fun `it can start on a genre`() = runBlocking {
        val narrowed = discover("mystery")
        narrowed.shown()
        until { narrowed.list.now.value.rows != null }
        assertEquals(listOf("discover mystery"), service.asked.filter { it.startsWith("discover") })
    }

    @Test fun `the genres offered begin with yours, without the ones you skip`() = opened {
        service.taste = Taste(genres = listOf("poetry"), avoid = listOf("fantasy"))
        list.load().join()
        assertEquals(listOf("poetry", "science-fiction"), model.genres(null).take(2))
        assertEquals(listOf("cooking", "poetry"), model.genres("cooking").take(2))
        assertFalse("fantasy" in model.genres(null))
    }

    @Test fun `without your answers there are none to change`() = runBlocking {
        service.taste = Taste(genres = listOf("poetry"))
        service.before = { if (it == "taste") throw BackendError(500, "", "") }
        model.shown()
        until { list.now.value.rows != null }
        assertNull("Saving over them would wipe them", model.taste.value)
        assertEquals("fantasy", model.genres(null).first())
        assertNull(model.askTaste())
        service.before = {}
        assertEquals(listOf("poetry"), model.askTaste()?.genres)
    }

    @Test fun `a row or a book that comes twice stands there once`() = opened {
        service.rows = listOf(SuggestionRow("x", "Because you loved It", items = listOf(pick("A"), pick("A"), pick("C"))), SuggestionRow("x", "Because you loved It", items = listOf(pick("B"))), SuggestionRow("x", "Because you loved Emma", items = listOf(pick("B"))))
        list.load().join()
        until { list.now.value.rows.orEmpty().map { row -> row.items.map { it.key } } == listOf(listOf("A", "C"), listOf("B")) }
    }

    @Test fun `answers saved on one Discover page count on every other`() = opened {
        val other = discover("horror")
        other.shown()
        until { other.list.now.value.rows != null }
        service.asked.clear()
        val mine = Taste(genres = listOf("poetry"))
        assertEquals(Outcome.Saved, other.saveTaste(mine))
        until { "discover" in service.asked && "discover horror" in service.asked }
        assertEquals(mine, model.taste.value)
    }

    @Test fun `your taste is saved, and then it asks anew`() = opened {
        val mine = Taste(genres = listOf("poetry"), maxPages = 300)
        assertEquals(Outcome.Saved, model.saveTaste(mine))
        assertEquals(mine, service.taste)
        assertEquals(mine, model.taste.value)
        until { service.asked.count { it == "discover" } == 2 }
        service.before = { if (it.startsWith("saveTaste")) throw BackendError(500, "", "") }
        assertEquals(Outcome.Failed("Couldn't save. ${BookActions.OUR_END}"), model.saveTaste(Taste()))
        assertEquals(mine, model.taste.value)
    }
}
