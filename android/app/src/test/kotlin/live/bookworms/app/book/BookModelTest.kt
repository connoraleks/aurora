package live.bookworms.app.book

import androidx.lifecycle.ViewModelStore
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BookDetails
import live.bookworms.app.data.BookRow
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LogEvent
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.stats.someStats
import live.bookworms.rules.BookSpeed
import live.bookworms.rules.FinishGoal
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class BookModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply {
        books = listOf(row("Piranesi", percent = 41.0, id = "c1"), row("Circe", "want_to_read", id = "c2"))
        book = BookRow("book-c1", "Piranesi", authors = listOf("Ana Writer"))
        details = BookDetails(description = "A house of statues.", pageCount = 272)
        log = listOf(LogEvent(1, "physical", 41.0, page = 112, createdAt = "2026-12-01T10:00:00Z"))
    }
    private val shelf by lazy { main.kept(ShelfModel(service, copiesIn(File(folder.root, "copies")), ME) { 0L }) }

    private fun test(work: suspend CoroutineScope.() -> Unit) = runBlocking { work() }
    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }

    private val lost = BackendError(null, "offline", "")

    @Test fun `your copy shows before anything has answered`() = test {
        shelf.load()
        service.before = { CompletableDeferred<Unit>().await() }
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        val state = model.state.value
        assertEquals("Piranesi", state.title)
        assertEquals(41.0, state.copy!!.percent, 0.0)
        assertNull(state.details)
        assertFalse(state.failed)
        assertEquals(BookState.Page.Shown, state.page)
    }

    @Test fun `then what the book is about, and your log`() = test {
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertEquals("A house of statues.", model.state.value.details!!.description)
        assertEquals(listOf(1L), model.state.value.log?.map { it.id })
        assertEquals(listOf("log c1"), service.asked.filter { it.startsWith("log") })
    }

    @Test fun `a day to finish it by is known once your goals are`() = test {
        // What an older version kept has no goals in it.
        service.stats = ReadingStats("2026-12-29")
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertNull(model.state.value.finish)
        service.stats = someStats.copy(finishGoals = listOf(FinishGoal("c1", "book-c1", "2027-01-05", club = FinishGoal.Club("k", "Early Birds")), FinishGoal("c1", "book-c1", "2027-01-10")))
        shelf.askStats()
        until { model.state.value.finish?.own?.finishBy == "2027-01-10" }
    }

    @Test fun `each change of your books asks for the log again`() = test {
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.log.isNullOrEmpty() }
        service.log = listOf(LogEvent(2, "physical", 50.0, createdAt = "2026-12-02T10:00:00Z")) + service.log
        shelf.refresh()
        until { model.state.value.log?.size == 2 }
    }

    @Test fun `others' reviews are asked for again once the shield is saved, not while it's on its way`() = test {
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        val asked = { service.asked.count { it.startsWith("readerReviews") } }
        val before = asked()
        val off = shelf.show("c1") { it.copy(spoilerShield = !it.spoilerShield) }
        delay(20)
        assertEquals(before, asked())
        shelf.keep(off)
        until { asked() == before + 1 }
    }

    @Test fun `how fast you read it is asked for once it's finished, and again with your books`() = test {
        service.speeds = listOf(BookSpeed("book-c1", "Piranesi", null, listening = false, pages = 272.0, seconds = 25_200.0, estimated = false))
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertEquals(emptyList<String>(), service.asked.filter { it.startsWith("readingSpeeds") })
        service.books = listOf(row("Piranesi", "finished", 100.0, id = "c1"))
        shelf.refresh()
        until { model.state.value.speeds == service.speeds }
        service.speeds = service.speeds.map { it.copy(pages = 100.0) }
        shelf.refresh()
        until { model.state.value.speeds == service.speeds }
        // One that doesn't come again stays.
        service.before = { if (it.startsWith("readingSpeeds")) throw lost }
        shelf.refresh()
        assertEquals(service.speeds, model.state.value.speeds)
        assertFalse(model.state.value.failed)
        assertEquals(listOf("readingSpeeds book-c1"), service.asked.filter { it.startsWith("readingSpeeds") }.distinct())
    }

    @Test fun `a comic's pages don't compare`() = test {
        service.speeds = listOf(BookSpeed("book-c1", "Piranesi", null, listening = false, pages = 272.0, seconds = 25_200.0, estimated = false))
        service.books = listOf(row("Piranesi", "finished", 100.0, id = "c1").let { it.copy(book = it.book.copy(comicKind = "collection")) })
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertEquals(emptyList<BookSpeed>(), model.state.value.speeds)
        assertEquals(emptyList<String>(), service.asked.filter { it.startsWith("readingSpeeds") })
    }

    @Test fun `without a connection it keeps what it knows, says so, and tries again`() = test {
        shelf.load()
        service.before = { throw lost }
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { model.state.value.failed }
        assertEquals("Piranesi", model.state.value.title)
        assertEquals(BookState.Page.Shown, model.state.value.page)
        service.before = {}
        model.reload()
        assertFalse(model.state.value.failed)
        assertEquals(272, model.state.value.details!!.pageCount)
    }

    @Test fun `what came once stays when asking again fails`() = test {
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        service.before = { throw lost }
        model.reload()
        assertTrue(model.state.value.failed)
        assertEquals("A house of statues.", model.state.value.details!!.description)
        assertEquals(1, model.state.value.log?.size)
    }

    @Test fun `a log that couldn't be loaded isn't an empty one`() = test {
        shelf.load()
        service.before = { if (it.startsWith("log")) throw lost }
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertNull("Nobody knows", model.state.value.log)
        assertTrue(model.state.value.failed)
        service.before = {}
        model.reload()
        assertEquals(1, model.state.value.log?.size)
        assertFalse(model.state.value.failed)
    }

    @Test fun `one thing that can't be had doesn't take the rest with it`() = test {
        shelf.load()
        service.before = { if (it.startsWith("ratings")) throw BackendError(500, "", "") }
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertTrue(model.state.value.failed)
        assertEquals("A house of statues.", model.state.value.details!!.description)
    }

    @Test fun `an answer that comes after the page was closed is dropped`() = test {
        shelf.load()
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        ViewModelStore().apply { put("book", model) }.clear()
        answer.complete(Unit)
        delay(50)
        assertNull(model.state.value.details)
    }

    @Test fun `a book that isn't in your library is the catalog's`() = test {
        shelf.load()
        service.book = BookRow("book-9", "Babel", authors = listOf("R. F. Kuang"), coverUrl = "https://x.example/c.jpg")
        val model = main.kept(BookModel(service, shelf, "book-9"))
        until { !model.state.value.loading }
        val state = model.state.value
        assertEquals(listOf("Babel", listOf("R. F. Kuang"), "https://x.example/c.jpg", null), listOf(state.title, state.authors, state.coverUrl, state.copy))
        assertEquals(BookState.Page.Shown, state.page)
        assertEquals("Only your own copies have a log", emptyList<String>(), service.asked.filter { it.startsWith("log") })
    }

    @Test fun `a book nobody knows isn't found, and one that can't be asked for isn't called missing`() = test {
        shelf.load()
        service.book = null
        val gone = main.kept(BookModel(service, shelf, "book-9"))
        until { !gone.state.value.loading }
        assertEquals(BookState.Page.NotFound, gone.state.value.page)
        service.before = { throw lost }
        val unknown = main.kept(BookModel(service, shelf, "book-9"))
        until { !unknown.state.value.loading }
        assertEquals(BookState.Page.Failed, unknown.state.value.page)
    }

    @Test fun `opened by the phone before your library is known, it waits`() = test {
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        assertEquals(BookState.Page.Loading, model.state.value.page)
        launch { shelf.load() }
        answer.complete(Unit)
        until { model.state.value.copy != null }
        until { !model.state.value.log.isNullOrEmpty() }
    }

    @Test fun `while your library isn't known, nothing says the book isn't in it`() = test {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it == "library") answer.await() }
        val load = launch { shelf.load() }
        until { "library" in service.asked }
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertEquals("Piranesi", model.state.value.book!!.title)
        assertEquals(BookState.Page.Loading, model.state.value.page)
        answer.complete(Unit)
        until { model.state.value.page == BookState.Page.Shown }
        assertEquals("c1", model.state.value.copy!!.id)
        load.join()
    }

    @Test fun `a library that couldn't be loaded isn't one without the book`() = test {
        service.before = { if (it == "library") throw lost }
        shelf.load()
        val model = main.kept(BookModel(service, shelf, "book-c1"))
        until { !model.state.value.loading }
        assertEquals(BookState.Page.Failed, model.state.value.page)
        service.before = {}
        model.reload()
        until { model.state.value.page == BookState.Page.Shown }
        assertEquals("c1", model.state.value.copy!!.id)
    }
}
