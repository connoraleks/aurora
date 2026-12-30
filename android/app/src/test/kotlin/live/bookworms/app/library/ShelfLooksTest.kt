package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.ShelfBack
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ShelfLooksTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private fun opened() = main.kept(ShelfLooks(service, copies, ME, notes))
    private val walnut = ShelfLook(ShelfStyle.Walnut, ShelfBack.Wood, ShelfEdge.Thin)
    private val sent get() = service.asked.filter { it.startsWith("save") }

    @Test fun `your account's, and last time's before it answers`() = runBlocking {
        service.built = walnut
        val first = opened()
        assertEquals("until it's known", ShelfLook(), first.look.value)
        first.load()
        assertEquals(walnut, first.look.value)
        service.before = { throw BackendError(null, "offline", "") }
        val next = opened()
        next.load()
        assertEquals(walnut, next.look.value)
        assertNull("nobody asked for it", next.problem.value)
    }

    @Test fun `a style shows at once, and only the style is saved`() = runBlocking {
        service.built = walnut
        val looks = opened().apply { load() }
        val answered = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) answered.await() }
        looks.pick(ShelfStyle.Oak)
        assertEquals(walnut.copy(style = ShelfStyle.Oak), looks.look.value)
        looks.pick(ShelfStyle.Oak)
        answered.complete(Unit)
        assertEquals(listOf("saveShelfStyle oak"), sent)
        assertEquals("the next time it's there before anything answers", walnut.copy(style = ShelfStyle.Oak), opened().look.value)
    }

    @Test fun `one that can't be saved goes back, and says so`() = runBlocking {
        service.built = walnut
        val looks = opened().apply { load() }
        service.before = { throw BackendError(null, "offline", "") }
        looks.pick(ShelfStyle.Oak)
        assertEquals(walnut, looks.look.value)
        assertEquals("Couldn't change your shelves. Try again.", looks.problem.value)
        service.before = {}
        looks.pick(ShelfStyle.Oak)
        assertNull(looks.problem.value)
        assertEquals(ShelfStyle.Oak, looks.look.value.style)
    }

    @Test fun `saved after all when only the answer was lost`() = runBlocking {
        val looks = opened().apply { load() }
        service.after = { if (it.startsWith("save")) throw BackendError(null, "lost", "") }
        looks.pick(ShelfStyle.Oak)
        assertEquals(ShelfStyle.Oak, looks.look.value.style)
        assertNull(looks.problem.value)
        assertEquals(walnut, looks.run { assertEquals(Outcome.Saved, save(walnut)); look.value })
    }

    @Test fun `trying a few quickly saves the last, not each`() = runBlocking {
        val looks = opened().apply { load() }
        val answered = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) answered.await() }
        listOf(ShelfStyle.Oak, ShelfStyle.Glass, ShelfStyle.White, ShelfStyle.Walnut).forEach(looks::pick)
        answered.complete(Unit)
        assertEquals(listOf("saveShelfStyle oak", "saveShelfStyle walnut"), sent)
        assertEquals(ShelfStyle.Walnut, looks.look.value.style)
    }

    @Test fun `one that failed doesn't undo the one you picked since`() = runBlocking {
        val looks = opened().apply { load() }
        val answered = CompletableDeferred<Unit>()
        service.before = {
            if (it == "saveShelfStyle oak") {
                answered.await()
                throw BackendError(null, "offline", "")
            }
        }
        looks.pick(ShelfStyle.Oak)
        looks.pick(ShelfStyle.Glass)
        answered.complete(Unit)
        assertEquals(ShelfStyle.Glass, looks.look.value.style)
        assertNull(looks.problem.value)
        assertEquals(ShelfStyle.Glass, service.built.style)
    }

    @Test fun `an answer from before you picked doesn't undo it`() = runBlocking {
        val looks = opened()
        val answered = CompletableDeferred<Unit>()
        service.after = { if (it == "shelfLook") answered.await() }
        val asking = async { looks.load() }
        yield()
        looks.pick(ShelfStyle.Oak)
        answered.complete(Unit)
        asking.await()
        assertEquals(ShelfStyle.Oak, looks.look.value.style)
    }

    @Test fun `the whole look changes only once it's saved`() = runBlocking {
        val looks = opened().apply { load() }
        service.before = { if (it.startsWith("save")) throw BackendError(400, "no", "") }
        assertTrue(looks.save(walnut) is Outcome.Failed)
        assertEquals(ShelfLook(), looks.look.value)
        val answered = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) answered.await() }
        val saving = async { looks.save(walnut) }
        yield()
        assertEquals(ShelfLook(), looks.look.value)
        assertEquals(Outcome.Busy, looks.save(walnut))
        answered.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals(walnut, looks.look.value)
        assertEquals(walnut, service.built)
    }
}
