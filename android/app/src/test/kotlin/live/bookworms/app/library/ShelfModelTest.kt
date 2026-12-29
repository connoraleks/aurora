package live.bookworms.app.library

import androidx.lifecycle.ViewModelStore
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.builtins.ListSerializer
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

@OptIn(ExperimentalCoroutinesApi::class)
class ShelfModelTest {
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { books = listOf(row("Piranesi", percent = 41.0), row("Circe", "finished", 100.0)) }
    private val root by lazy { File(folder.root, "copies") }
    private val copies by lazy { SavedCopies(root) }
    private var clock = 0L

    private fun model() = ShelfModel(service, copies, ME) { clock }

    @Before fun start() = Dispatchers.setMain(UnconfinedTestDispatcher())
    @After fun stop() = Dispatchers.resetMain()

    private fun fails(status: Int?) {
        service.before = { throw BackendError(status, "", "") }
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun ShelfModel.titles() = (state.value as? ShelfState.Books)?.shelves?.flatMap { it.books }?.map { it.book.title }
    private suspend fun saved() = copies.read(ME, "library", ListSerializer(ShelfRow.serializer()))?.map { it.id }

    /** As when it was open before. */
    private suspend fun openedBefore() = model().load()

    @Test fun `your books stand on a shelf for each status, and are counted`() = runBlocking {
        val model = model().apply { load() }
        val books = model.state.value as ShelfState.Books
        assertEquals(listOf("Reading now" to listOf("Piranesi"), "Read" to listOf("Circe")), books.shelves.map { shelf -> shelf.title to shelf.books.map { it.book.title } })
        assertEquals(listOf(2, 1, null), books.run { listOf(count, read, old) })
    }

    @Test fun `last time's show first, then the new ones`() = runBlocking {
        openedBefore()
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        service.books = listOf(row("Emma"))
        val model = model()
        val loading = launch { model.load() }
        until { model.titles() == listOf("Piranesi", "Circe") }
        assertEquals(null, (model.state.value as ShelfState.Books).old)
        answer.complete(Unit)
        loading.join()
        assertEquals(listOf("Emma"), model.titles())
        assertEquals(listOf("Emma"), saved())
    }

    @Test fun `without a connection last time's stay, and it says they're old`() = runBlocking {
        openedBefore()
        fails(null)
        val model = model().apply { load() }
        assertEquals(listOf("Piranesi", "Circe"), model.titles())
        assertEquals(Old.Offline, (model.state.value as ShelfState.Books).old)
    }

    @Test fun `when the service fails they stay too, for another reason`() = runBlocking {
        openedBefore()
        fails(500)
        val model = model().apply { load() }
        assertEquals(listOf("Piranesi", "Circe"), model.titles())
        assertEquals(Old.Failed, (model.state.value as ShelfState.Books).old)
    }

    @Test fun `with nothing from last time, it says what went wrong and never that you have no books`() = runBlocking {
        fails(null)
        assertEquals(ShelfState.Failed(offline = true), model().apply { load() }.state.value)
        fails(500)
        assertEquals(ShelfState.Failed(offline = false), model().apply { load() }.state.value)
    }

    @Test fun `empty is only what the service just said`() = runBlocking {
        service.books = emptyList()
        assertEquals(ShelfState.Empty, model().apply { load() }.state.value)
        fails(null)
        val next = model().apply { load() }
        assertEquals(ShelfState.Failed(offline = true), next.state.value)
        service.before = {}
        service.books = listOf(row("Emma"))
        next.load()
        assertEquals(listOf("Emma"), next.titles())
    }

    /** A status from a newer version has no shelf here, but its book is one of yours. */
    @Test fun `a book this version can't place doesn't make the library empty`() = runBlocking {
        service.books = listOf(row("Emma", status = "lent_to_the_moon"))
        assertEquals(ShelfState.Books(emptyList(), count = 1, read = 0), model().apply { load() }.state.value)
    }

    @Test fun `an older load that ends last is dropped`() = runBlocking {
        val old = CompletableDeferred<Unit>()
        service.before = { old.await() }
        val model = model()
        val first = launch { model.load() }
        until { service.asked.size == 1 }
        service.before = {}
        service.books = listOf(row("Emma"))
        model.load(force = true)
        service.books = listOf(row("Older"))
        old.complete(Unit)
        first.join()
        assertEquals(listOf("Emma"), model.titles())
        assertEquals(listOf("Emma"), saved())
    }

    @Test fun `an older load that fails last changes nothing either`() = runBlocking {
        val old = CompletableDeferred<Unit>()
        service.before = {
            old.await()
            throw BackendError(null, "", "")
        }
        val model = model()
        val first = launch { model.load() }
        until { service.asked.size == 1 }
        service.before = {}
        model.load(force = true)
        old.complete(Unit)
        first.join()
        assertEquals(null, (model.state.value as ShelfState.Books).old)
    }

    @Test fun `an answer after signing out writes nothing`() = runBlocking {
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val model = model()
        val account = ViewModelStore().apply { put("shelf", model) }
        val loading = launch { model.load() }
        until { service.asked.size == 1 }
        account.clear()
        copies.clear()
        answer.complete(Unit)
        withTimeout(5_000) { loading.join() }
        assertEquals(ShelfState.Loading, model.state.value)
        assertFalse(root.exists())
    }

    @Test fun `two loads at once ask once`() = runBlocking {
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val model = model()
        val both = List(2) { launch { model.load() } }
        until { service.asked.size == 1 }
        answer.complete(Unit)
        both.forEach { it.join() }
        assertEquals(listOf("library"), service.asked)
        assertEquals(listOf("Piranesi", "Circe"), model.titles())
    }

    @Test fun `a page that goes away doesn't stop the load`() = runBlocking {
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val model = model()
        val page = launch { model.load() }
        until { service.asked.size == 1 }
        page.cancel()
        answer.complete(Unit)
        until { model.titles() != null }
    }

    @Test fun `it asks again after a minute, or when told to`() = runBlocking {
        val model = model().apply { load() }
        clock = 59_000
        model.load()
        assertEquals(1, service.asked.size)
        model.load(force = true)
        assertEquals(2, service.asked.size)
        clock += 60_000
        model.load()
        assertEquals(3, service.asked.size)
    }

    @Test fun `after a load that failed it asks again at once, however new the books are`() = runBlocking {
        val model = model().apply { load() }
        fails(null)
        model.load(force = true)
        assertEquals(Old.Offline, (model.state.value as ShelfState.Books).old)
        service.before = {}
        model.load()
        assertEquals(null, (model.state.value as ShelfState.Books).old)
    }

    @Test fun `a load that failed doesn't count`() = runBlocking {
        fails(null)
        val model = model().apply { load() }
        service.before = {}
        model.load()
        assertEquals(listOf("Piranesi", "Circe"), model.titles())
        assertTrue(service.asked.size == 2)
    }

    companion object {
        /** Puts [books] on the phone, as a load would have. */
        suspend fun keep(copies: SavedCopies, books: List<ShelfRow>) = copies.write(ME, "library", ListSerializer(ShelfRow.serializer()), books)
    }
}
