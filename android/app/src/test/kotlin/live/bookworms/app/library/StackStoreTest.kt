package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Your stacks: their names, and all that puts books in and takes them out. */
class StackStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    /** a, b and c are stacked in the order b, c, a. d and e stand by themselves. */
    private val service = FakeBackend().apply {
        books = listOf("a" to 3, "b" to 1, "c" to 2).map { (id, place) -> row("Book $id", id = id).copy(stackId = "t1", stackPlace = place) } + listOf("d", "e", "f").map { row("Book $it", id = it) }
        stacks = mapOf("t1" to "Beach reads")
    }
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME) { 0L }) }
    private val actions by lazy { main.kept(BookActions(service, shelf, notes)) }
    private fun store() = main.kept(StackStore(service, shelf, actions, copies, ME, notes))

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")

    private fun opened(work: suspend CoroutineScope.(StackStore) -> Unit) = runBlocking {
        shelf.load()
        val store = store().apply { load() }
        until { asked("automaticStackNames").isNotEmpty() }
        service.asked.clear()
        work(store)
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun rows(vararg ids: String) = ids.map { shelf.row(it)!! }
    private fun stacked(stack: String) = shelf.books.value!!.filter { it.stackId == stack }.sortedBy { it.stackPlace }.map { it.id }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun changes() = service.asked.filter { it.startsWith("stackBooks") || it.startsWith("unstack") || it.startsWith("renameStack") || it.startsWith("removeStack") || it.startsWith("orderStack") }
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }
    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw lost }
    }

    // Names

    @Test fun `last time's names first, then the saved ones, then the website's`() = runBlocking {
        store().load()
        val saved = CompletableDeferred<Unit>()
        val website = CompletableDeferred<Unit>()
        service.stacks = mapOf("t1" to "Stack")
        service.automatic = mapOf("t1" to "Dune")
        service.before = {
            if (it == "stackNames") saved.await()
            if (it == "automaticStackNames") website.await()
        }
        val store = store()
        val loading = async { store.load() }
        until { store.names.value == mapOf("t1" to "Beach reads") }
        saved.complete(Unit)
        loading.await()
        assertEquals("the website's lookups aren't waited for", mapOf("t1" to "Stack"), store.names.value)
        website.complete(Unit)
        until { store.names.value == mapOf("t1" to "Dune") }
        service.before = { throw lost }
        store.load()
        assertEquals("what can't be asked stays", mapOf("t1" to "Dune"), store.names.value)
    }

    @Test fun `the website's name never takes the place of one you typed since`() = opened { store ->
        val website = CompletableDeferred<Unit>()
        service.automatic = mapOf("t1" to "Ana Writer")
        service.before = { if (it == "automaticStackNames") website.await() }
        store.load()
        until { asked("automaticStackNames").isNotEmpty() }
        service.automatic = emptyMap()
        assertEquals(Outcome.Saved, store.rename("t1", "  Summer  "))
        website.complete(Unit)
        until { asked("automaticStackNames").size == 2 }
        assertEquals("Summer", store.names.value?.get("t1"))
        assertEquals(listOf("renameStack t1 Summer"), changes())
    }

    @Test fun `a new name shows at once, and goes back when it didn't save`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("renameStack")) {
                answer.await()
                throw broken
            }
        }
        val saving = async { store.rename("t1", "Summer") }
        until { store.names.value?.get("t1") == "Summer" }
        assertEquals(Outcome.Busy, store.rename("t1", "Summer"))
        answer.complete(Unit)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), saving.await())
        assertEquals("Beach reads", store.names.value?.get("t1"))
    }

    @Test fun `without a name it's called after its books again`() = opened { store ->
        service.automatic = mapOf("t1" to "Ana Writer")
        assertEquals(Outcome.Saved, store.rename("t1", " "))
        assertEquals(listOf("renameStack t1 Ana Writer by itself"), changes())
        assertEquals("Ana Writer", store.names.value?.get("t1"))
    }

    @Test fun `a name of its own that's too long for the database is cut`() = opened { store ->
        val long = "Is It Wrong to Try to Pick Up Girls in a Dungeon? On the Side: Sword Oratoria"
        service.books = service.books.map { if (it.stackId == "t1") it.copy(book = it.book.copy(authors = listOf(long))) else it }
        shelf.refresh()
        assertEquals(Outcome.Saved, store.rename("t1", ""))
        assertEquals(long.take(60).trim(), service.stacks["t1"])
        // Made again it still has that name by itself.
        store.takeOut(rows("c"))
        store.takeOut(rows("a"))
        service.asked.clear()
        notes.undo()
        until { asked("orderStack").isNotEmpty() }
        assertEquals(emptyList<String>(), asked("renameStack"))
    }

    @Test fun `a new name whose answer got lost is looked for, and a stack that's gone says so`() = opened { store ->
        loses("renameStack")
        assertEquals(Outcome.Saved, store.rename("t1", "Summer"))
        service.after = {}
        service.stacks = emptyMap()
        service.books = service.books.map { it.copy(stackId = null, stackPlace = 0) }
        assertEquals(Outcome.Failed("That stack isn't there anymore."), store.rename("t1", "Winter"))
        until { stacked("t1").isEmpty() }
    }

    // Stacking

    @Test fun `books of one status make a stack named after what they share`() = opened { store ->
        assertNull(store.refuses(rows("d", "e")))
        assertEquals(Outcome.Saved, store.stack(rows("d", "e")))
        assertEquals(listOf("stackBooks d,e Ana Writer null"), changes())
        val made = shelf.row("d")!!.stackId!!
        assertEquals(listOf("d", "e"), stacked(made).sorted())
        assertEquals("Ana Writer", store.names.value?.get(made))
        assertEquals("Stacked 2 books", notes.now.value?.text)
        notes.undo()
        until { stacked(made).isEmpty() && service.books.none { it.stackId == made } }
        assertEquals("unstack d,e", changes().last())
    }

    @Test fun `a stack among them takes the others in, and Undo takes out only those`() = opened { store ->
        assertEquals(Outcome.Saved, store.stack(rows("a", "d")))
        assertEquals(listOf("stackBooks a,d null t1"), changes())
        assertEquals("Added to the stack", notes.now.value?.text)
        assertEquals("a keeps its place, and d has none yet", listOf("d", "b", "c", "a"), stacked("t1"))
        notes.undo()
        until { stacked("t1") == listOf("b", "c", "a") }
        assertEquals("unstack d", changes().last())
    }

    @Test fun `no way back when a book left another stack for it`() = opened { store ->
        store.stack(rows("d", "e"))
        store.stack(rows("a", "d"))
        assertEquals("Added to the stack", notes.now.value?.text)
        assertNull("taking it out again wouldn't bring it back there", notes.now.value?.undo)
        assertNull("and the one it left behind stands by itself", shelf.row("e")!!.stackId)
    }

    @Test fun `what can't be stacked says why, and asks nothing`() = opened { store ->
        service.books = service.books.map { if (it.id == "e") it.copy(status = "finished") else it }
        shelf.refresh()
        service.asked.clear()
        assertEquals("Stacks hold books with one status, like all Read.", store.refuses(rows("d", "e")))
        assertEquals("Those are one stack already.", store.refuses(rows("a", "b")))
        assertEquals(emptyList<String>(), service.asked)
    }

    @Test fun `when it fails nothing shows as stacked`() = opened { store ->
        fails("stackBooks", broken)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), store.stack(rows("d", "e")))
        assertNull(shelf.row("d")!!.stackId)
        assertNull(notes.now.value)
        fails("stackBooks", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.stack(rows("d", "e")))
    }

    @Test fun `a lost answer is looked for, so there's no second stack`() = opened { store ->
        loses("stackBooks")
        assertEquals(Outcome.Saved, store.stack(rows("d", "e")))
        assertEquals("Stacked 2 books", notes.now.value?.text)
        assertEquals(1, changes().size)
        assertEquals(2, service.stacks.size)
        assertNotNull(store.names.value?.get(shelf.row("d")!!.stackId))
    }

    @Test fun `the stack to add to is gone`() = opened { store ->
        service.stacks = emptyMap()
        service.books = service.books.map { it.copy(stackId = null, stackPlace = 0) }
        assertEquals(Outcome.Failed("That stack isn't there anymore."), store.stack(rows("a", "d")))
        until { stacked("t1").isEmpty() }
    }

    // Taking out and apart

    @Test fun `a book comes out at once, and Undo puts it back where it stood`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("unstack")) answer.await() }
        val taking = async { store.takeOut(rows("c")) }
        until { stacked("t1") == listOf("b", "a") }
        answer.complete(Unit)
        assertEquals(Outcome.Saved, taking.await())
        assertEquals("Taken out of the stack", notes.now.value?.text)
        notes.undo()
        until { stacked("t1") == listOf("b", "c", "a") && service.books.find { it.id == "a" }?.stackPlace == 3 }
        assertEquals(listOf("unstack c", "stackBooks b,c,a null t1", "orderStack t1 b,c,a"), changes())
    }

    @Test fun `one that came apart is made again, with the name you gave it`() = opened { store ->
        store.takeOut(rows("c"))
        store.takeOut(rows("a"))
        assertEquals("one left alone stands by itself", emptyList<String>(), stacked("t1"))
        assertEquals(emptyMap<String, String>(), service.stacks)
        service.asked.clear()
        notes.undo()
        until { changes().size == 3 }
        val made = service.stacks.keys.single()
        assertEquals(listOf("stackBooks b,a Beach reads null", "renameStack $made Beach reads", "orderStack $made b,a"), changes())
        until { stacked(made) == listOf("b", "a") && store.names.value?.get(made) == "Beach reads" }
    }

    @Test fun `made again, it's looked for when an answer got lost, and gets its name and order all the same`() = opened { store ->
        store.takeOut(rows("c"))
        store.takeOut(rows("a"))
        service.asked.clear()
        service.after = { if (it.startsWith("stackBooks") || it.startsWith("renameStack") || it.startsWith("orderStack")) throw lost }
        notes.undo()
        until { asked("orderStack").isNotEmpty() }
        val made = service.stacks.keys.single()
        until { stacked(made) == listOf("b", "a") && store.names.value?.get(made) == "Beach reads" }
        assertEquals("Beach reads", service.stacks[made])
        assertNull("nothing says it failed", notes.now.value)
    }

    @Test fun `nothing is made again of a single book`() = opened { store ->
        store.takeOut(rows("c"))
        store.takeOut(rows("a"))
        service.asked.clear()
        service.books = service.books.filter { it.id != "a" }
        shelf.refresh()
        notes.undo()
        until { notes.now.value?.text == "The other books of that stack aren't there anymore." }
        assertEquals(emptyList<String>(), changes())
    }

    @Test fun `a book that was moved meanwhile stays out of what Undo puts back`() = opened { store ->
        store.takeOut(rows("c"))
        service.books = service.books.map { if (it.id == "c") it.copy(status = "finished") else it }
        shelf.refresh()
        notes.undo()
        until { asked("stackBooks") == listOf("stackBooks b,a null t1") }
    }

    @Test fun `taking out that failed puts it back, and a lost answer is looked for`() = opened { store ->
        fails("unstack", broken)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), store.takeOut(rows("c")))
        assertEquals(listOf("b", "c", "a"), stacked("t1"))
        service.before = {}
        loses("unstack")
        assertEquals(Outcome.Saved, store.takeOut(rows("c")))
        assertEquals(listOf("b", "a"), stacked("t1"))
    }

    @Test fun `a whole stack comes apart, and its books stay`() = opened { store ->
        assertEquals(Outcome.Saved, store.takeApart("t1"))
        assertEquals("Unstacked 3 books", notes.now.value?.text)
        assertEquals(emptyList<String>(), stacked("t1"))
        assertEquals(6, shelf.books.value!!.size)
        assertEquals(listOf("removeStack t1"), changes())
        assertTrue(service.stacks.isEmpty())
    }

    @Test fun `taking apart that failed puts it back`() = opened { store ->
        fails("removeStack", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.takeApart("t1"))
        assertEquals(listOf("b", "c", "a"), stacked("t1"))
        assertNull(notes.now.value)
    }

    @Test fun `it waits for a change to one of its books`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setStatus")) answer.await() }
        val moving = async { actions.setStatus(rows("d").single(), "want_to_read") }
        until { asked("setStatus").isNotEmpty() }
        val stacking = async { store.stack(rows("d", "e")) }
        delay(30)
        assertEquals(emptyList<String>(), changes())
        answer.complete(Unit)
        moving.await()
        stacking.await()
        assertEquals(1, changes().size)
    }

    @Test fun `a stack in your order, at once, and back when it didn't save`() = opened { store ->
        fails("orderStack", broken)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), store.arrange("t1", listOf("a", "b", "c")))
        assertEquals(listOf("b", "c", "a"), stacked("t1"))
        service.before = {}
        loses("orderStack")
        assertEquals(Outcome.Saved, store.arrange("t1", listOf("a", "b", "c")))
        assertEquals(listOf("a", "b", "c"), stacked("t1"))
        assertEquals(listOf("a", "b", "c"), store.books("t1").map { it.id })
    }

    @Test fun `back to the order that's still being saved, it's the last that stands`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("orderStack")) answer.await() }
        val moves = listOf(listOf("a", "b", "c"), listOf("c", "b", "a"), listOf("a", "b", "c")).map { order ->
            async { store.arrange("t1", order) }.also { until { stacked("t1") == order } }
        }
        assertEquals("the same once more", Outcome.Busy, store.arrange("t1", listOf("a", "b", "c")))
        answer.complete(Unit)
        assertEquals(List(3) { Outcome.Saved }, moves.map { it.await() })
        assertEquals(listOf("a", "b", "c"), stacked("t1"))
        assertEquals(3, asked("orderStack").size)
    }
}
