package live.bookworms.app.library

import androidx.lifecycle.ViewModelStore
import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.builtins.ListSerializer
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadingStats
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.data.ShelfRow
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.DayActivity
import live.bookworms.rules.FinishEstimate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ShelfModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { books = listOf(row("Piranesi", percent = 41.0), row("Circe", "finished", 100.0)) }
    private val root by lazy { File(folder.root, "copies") }
    private val copies by lazy { copiesIn(root) }
    private var clock = 0L

    private fun model() = main.kept(ShelfModel(service, copies, ME) { clock })

    private fun fails(status: Int?) {
        service.before = { throw BackendError(status, "", "") }
    }

    /** How often your books were asked for. */
    private fun loads() = service.asked.count { it == "library" }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun ShelfModel.titles() = books.value?.map { it.book.title }
    private suspend fun saved() = copies.read(ME, "library", ListSerializer(ShelfRow.serializer()))?.map { it.id }

    /** As when it was open before. */
    private suspend fun openedBefore() = model().load()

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
        assertEquals(ShelfState.Books(), model().apply { load() }.state.value)
    }

    @Test fun `an older load that ends last is dropped`() = runBlocking {
        val old = CompletableDeferred<Unit>()
        service.before = { old.await() }
        val model = model()
        val first = launch { model.load() }
        until { loads() == 1 }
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
        until { loads() == 1 }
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
        until { loads() == 1 }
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
        until { loads() == 1 }
        answer.complete(Unit)
        both.forEach { it.join() }
        assertEquals(1, loads())
        assertEquals(listOf("Piranesi", "Circe"), model.titles())
    }

    @Test fun `a page that goes away doesn't stop the load`() = runBlocking {
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val model = model()
        val page = launch { model.load() }
        until { loads() == 1 }
        page.cancel()
        answer.complete(Unit)
        until { model.titles() != null }
    }

    @Test fun `it asks again after a minute, or when told to`() = runBlocking {
        val model = model().apply { load() }
        clock = 59_000
        model.load()
        assertEquals(1, loads())
        model.load(force = true)
        assertEquals(2, loads())
        clock += 60_000
        model.load()
        assertEquals(3, loads())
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
        assertTrue(loads() == 2)
    }

    @Test fun `what you're reading has the book you were last in first, and up next keeps the shelf's order`() {
        val books = listOf(row("A", updated = "2026-12-05T10:00:00Z"), row("B").copy(lastActiveAt = "2026-12-20T10:00:00Z"), row("C", "want_to_read"), row("D", "want_to_read"), row("E", "finished"))
        assertEquals(listOf("B", "A"), books.reading().map { it.id })
        assertEquals(listOf("C", "D"), books.upNext().map { it.id })
    }

    @Test fun `when you'll finish comes along, and stays when it can't be asked`() = runBlocking {
        service.stats = ReadingStats("2026-12-29", mapOf("Piranesi" to FinishEstimate("60% left", 5.0, 3, "2027-01-01")))
        val model = model().apply { load() }
        until { model.stats.value != null }
        service.before = { if (it.startsWith("stats")) throw BackendError(500, "", "") }
        model.load(force = true)
        assertEquals("60% left", model.stats.value?.estimates?.get("Piranesi")?.remaining)
        // And without a connection the app still knows it from last time.
        until { runBlocking { copies.read(ME, "stats", ReadingStats.serializer()) } != null }
        fails(null)
        val next = model()
        next.load()
        assertEquals("60% left", next.stats.value?.estimates?.get("Piranesi")?.remaining)
    }

    @Test fun `it says when your week couldn't be asked, and why`() = runBlocking {
        service.before = { if (it.startsWith("stats")) throw BackendError(500, "", "") }
        val model = model().apply { load() }
        assertEquals(Old.Failed, model.statsLost.value)
        assertEquals(null, model.stats.value)
        service.before = {}
        service.stats = week
        assertEquals(true, model.askStats())
        assertEquals(null, model.statsLost.value)
        // Now that it's known it stays, and is from last time.
        service.before = { if (it.startsWith("stats")) throw BackendError(null, "", "") }
        assertEquals(false, model.askStats())
        assertEquals(Old.Offline, model.statsLost.value)
        assertEquals(week, model.stats.value)
    }

    @Test fun `closing the card for a goal holds for what's kept, and for an answer from before it`() = runBlocking {
        service.stats = week.copy(goalPrompt = 2027)
        val model = model().apply { load() }
        until { model.stats.value?.goalPrompt == 2027 }
        model.askForGoal(2027, ask = false)
        assertEquals(null, model.stats.value?.goalPrompt)
        until { runBlocking { copies.read(ME, "stats", ReadingStats.serializer())?.let { it.goalPrompt == null } == true } }
        model.askStats()
        assertEquals(null, model.stats.value?.goalPrompt)
        // That didn't save.
        model.askForGoal(2027, ask = true)
        assertEquals(2027, model.stats.value?.goalPrompt)
        // Another year's is another card.
        model.askForGoal(2027, ask = false)
        service.stats = week.copy(goalPrompt = 2028)
        model.askStats()
        assertEquals(2028, model.stats.value?.goalPrompt)
    }

    @Test fun `what an older version kept doesn't count as knowing your week`() = runBlocking {
        copies.write(ME, "stats", ReadingStats.serializer(), ReadingStats("2026-12-28"))
        fails(null)
        assertEquals(Old.Offline, model().apply { load() }.statsLost.value)
    }

    @Test fun `an older answer about your week that comes last is dropped`() = runBlocking {
        val slow = CompletableDeferred<Unit>()
        val model = model().apply { load() }
        service.after = { if (it == "stats") slow.await() }
        val first = launch { model.askStats() }
        until { service.asked.count { it.startsWith("stats") } == 2 }
        service.after = {}
        service.stats = week
        model.askStats()
        slow.complete(Unit)
        first.join()
        assertEquals(week, model.stats.value)
    }

    private val week = ReadingStats("2026-12-29", lastSevenDays = listOf(DayActivity("2026-12-29", pages = 20)))

    @Test fun `which books are private isn't known until it's asked`() = runBlocking {
        service.private = setOf("Circe")
        service.before = { if (it == "privateIds") throw BackendError(500, "", "") }
        val model = model().apply { load() }
        assertEquals(null, model.private.value)
        service.before = {}
        model.load(force = true)
        until { model.private.value == setOf("Circe") }
    }

    @Test fun `finds a copy by its book`() = runBlocking {
        val model = model().apply { load() }
        assertEquals("Circe", model.byBook("book-Circe")?.id)
        assertEquals(null, model.byBook("book-Emma"))
    }

    companion object {
        /** Puts [books] on the phone, as a load would have. */
        suspend fun keep(copies: SavedCopies, books: List<ShelfRow>) = copies.write(ME, "library", ListSerializer(ShelfRow.serializer()), books)
    }
}
