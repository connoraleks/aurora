package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.SavedCopies
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class TagStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().apply { tags = mapOf("a" to listOf("beach")) }
    private val copies by lazy { SavedCopies(File(folder.root, "copies")) }

    private fun store() = main.kept(TagStore(service, copies, ME))
    private fun TagStore.on(id: String) = index.value!!.on(id)

    @Test fun `last time's tags when there's no connection, and none is not what a failure looks like`() = runBlocking {
        service.before = { throw BackendError(null, "", "") }
        assertNull(store().apply { load() }.index.value)
        service.before = {}
        store().load()
        service.before = { throw BackendError(null, "", "") }
        assertEquals(listOf("beach"), store().apply { load() }.on("a"))
    }

    @Test fun `a tag shows at once, and stays when it's saved`() = runBlocking {
        val store = store().apply { load() }
        val answer = CompletableDeferred<Unit>()
        service.before = { answer.await() }
        val adding = launch { assertEquals(Outcome.Saved, store.add("b", "zoo")) }
        withTimeout(2_000) { while (store.on("b").isEmpty()) delay(5) }
        assertEquals("the same twice is one", Outcome.Busy, store.add("b", "Zoo"))
        answer.complete(Unit)
        adding.join()
        assertEquals(listOf("zoo"), store.on("b"))
        assertEquals(1, service.asked.count { it == "addTag b zoo" })
        assertEquals(Outcome.Saved, store.remove("b", "zoo"))
        assertEquals(emptyList<String>(), store.on("b"))
    }

    @Test fun `what didn't save goes back`() = runBlocking {
        val store = store().apply { load() }
        service.before = { if ("Tag" in it) throw BackendError(400, "", "") }
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), store.add("a", "zoo"))
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), store.remove("a", "beach"))
        assertEquals(listOf("beach"), store.on("a"))
        service.before = { throw BackendError(null, "", "") }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.add("a", "zoo"))
        assertEquals(listOf("beach"), store.on("a"))
    }

    @Test fun `a lost answer is looked up`() = runBlocking {
        val store = store().apply { load() }
        service.after = { if ("Tag" in it) throw BackendError(null, "", "") }
        assertEquals(Outcome.Saved, store.add("a", "zoo"))
        assertEquals(listOf("beach", "zoo"), store.on("a"))
        assertEquals(Outcome.Saved, store.remove("a", "beach"))
        assertEquals(listOf("zoo"), store.on("a"))
    }

    @Test fun `a load that answers late doesn't undo a change`() = runBlocking {
        val store = store().apply { load() }
        val answer = CompletableDeferred<Unit>()
        service.after = { if (it == "tags") answer.await() }
        val loading = launch { store.load() }
        withTimeout(2_000) { while (service.asked.count { it == "tags" } < 2) delay(5) }
        store.add("a", "zoo")
        assertEquals(listOf("beach", "zoo"), store.on("a"))
        answer.complete(Unit)
        loading.join()
        assertEquals(listOf("beach", "zoo"), store.on("a"))
        service.before = { throw BackendError(null, "", "") }
        assertEquals("also on the phone", listOf("beach", "zoo"), store().apply { load() }.on("a"))
    }
}
