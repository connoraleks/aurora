package live.bookworms.app.author

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.getValue
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.add
import live.bookworms.app.data.AuthorAnswer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.MainNow
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.library.row
import live.bookworms.app.shell.AuthorKey
import live.bookworms.rules.FoundBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AuthorModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply {
        books = listOf(row("Emma", "finished", author = "Jane Austen", rating = 8, id = "c1"), row("Circe", author = "Madeline Miller", id = "c2"))
        author = AuthorAnswer(books = listOf(byAusten("Emma", "OL1W"), byAusten("Persuasion", "OL2W")), favorite = false)
    }
    private val shelf by lazy { main.kept(ShelfModel(service, SavedCopies(File(folder.root, "copies")), ME) { 0L }) }
    private val adding by lazy { main.kept(Adding(service, shelf, main.kept(BookActions(service, shelf, Notes())))) }
    private val model by lazy { main.kept(AuthorModel(service, shelf, AuthorKey("Jane Austen", "OL9A"))) }

    private fun byAusten(title: String, id: String) = FoundBook(title, authors = listOf("Jane Austen"), openLibraryId = id)
    private val now get() = model.state.value
    private val titles get() = now.space.standalone.map { it.title }
    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun open(work: suspend CoroutineScope.() -> Unit) = runBlocking {
        shelf.load()
        work()
    }

    @Test fun `your books by them show at once, and theirs as they come`() = open {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("authorPage")) held.await() }
        assertEquals(listOf("Emma"), titles)
        assertEquals("Loading the rest of their books…", now.note)
        assertEquals(1, now.space.numbers.read)
        held.complete(Unit)
        until { titles.size == 2 }
        assertEquals(listOf("Emma", "Persuasion"), titles)
        assertNull(now.note)
        assertTrue("authorPage Jane Austen OL9A" in service.asked)
    }

    @Test fun `with none of yours it says they're on their way, or that there are none`() = open {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("authorPage")) held.await() }
        service.author = AuthorAnswer()
        val nobody = main.kept(AuthorModel(service, shelf, AuthorKey("Nobody")))
        assertEquals("Loading their books…", nobody.state.value.note)
        held.complete(Unit)
        until { nobody.state.value.note == "No books found." }
    }

    @Test fun `what can't be loaded is said, and may be asked again`() = open {
        service.before = { if (it.startsWith("authorPage")) throw BackendError(null, "offline", "") }
        until { now.failed }
        assertEquals("Couldn't load the books by Jane Austen. Try again in a moment.", now.note)
        assertEquals(listOf("Emma"), titles)
        service.before = {}
        model.load()
        assertFalse(now.failed)
        assertEquals(2, titles.size)
        service.before = { throw BackendError(500, "", "") }
        model.load()
        assertFalse("What came before stays, without a word", now.failed)
        assertEquals(2, titles.size)
    }

    @Test fun `one you add turns into yours`() = open {
        until { titles.size == 2 }
        adding.add(now.space.standalone.last().candidate!!, "want_to_read")
        assertEquals(listOf("finished", "want_to_read"), now.space.standalone.map { it.status })
        assertEquals("cat-Persuasion", now.space.standalone.last().bookId)
    }

    @Test fun `a favorite shows at once, and goes back when it didn't save`() = open {
        assertNull("Not known yet, so not to be changed", AuthorState().favorite)
        until { now.favorite == false }
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setFavorite")) held.await() }
        model.setFavorite(true) {}
        assertEquals(true, now.favorite)
        assertTrue(now.saving)
        model.setFavorite(false) {} // Twice does nothing.
        held.complete(Unit)
        until { !now.saving }
        assertEquals(listOf("setFavoriteAuthor Jane Austen true"), service.asked.filter { it.startsWith("setFavorite") })

        service.before = { if (it.startsWith("setFavorite")) throw BackendError(500, "", "") }
        val said = mutableListOf<String>()
        model.setFavorite(false, said::add)
        until { said.isNotEmpty() }
        assertEquals(true, now.favorite)
        assertEquals(listOf("Couldn't save. ${BookActions.OUR_END}"), said)
    }

    @Test fun `a favorite whose answer got lost shows what was saved`() = open {
        until { now.favorite == false }
        service.after = { if (it.startsWith("setFavorite")) throw BackendError(null, "offline", "") }
        val said = mutableListOf<String>()
        model.setFavorite(true, said::add)
        until { !now.saving }
        assertEquals(true, now.favorite)
        assertEquals(emptyList<String>(), said)
    }
}
