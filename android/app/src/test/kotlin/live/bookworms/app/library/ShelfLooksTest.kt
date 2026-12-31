package live.bookworms.app.library

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.rules.Keepsake
import live.bookworms.rules.KeepsakeSpot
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

    @Test fun `an answer that comes late doesn't take back the keepsake you got since`() = runBlocking {
        val looks = opened()
        val late = CompletableDeferred<Unit>()
        service.earned = listOf(Keepsake.BookendLeft)
        service.after = { if (it == "bookcase") late.await() }
        val first = async { looks.load() }
        while ("bookcase" !in service.asked) yield()
        service.after = {}
        service.earned = listOf(Keepsake.BookendLeft, Keepsake.Bookends)
        service.built = walnut
        looks.load()
        assertEquals(service.earned, looks.earned.value)
        late.complete(Unit)
        first.await()
        assertEquals(service.earned, looks.earned.value)
        assertEquals(walnut, looks.look.value)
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
        service.after = { if (it == "bookcase") answered.await() }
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

    // Keepsakes

    private val plant = Keepsake.Plant
    private val cat = Keepsake.Cat
    private val out = ShelfLook(ShelfStyle.Oak, keepsakes = listOf(cat, plant, Keepsake.Mug), spots = mapOf(cat to KeepsakeSpot("want")))
    private val spot = KeepsakeSpot("reading", "c1", 0.5)
    private suspend fun set() = opened().apply {
        service.built = out
        service.earned = listOf(plant, cat, Keepsake.Mug)
        load()
    }

    @Test fun `your keepsakes, and last time's before it answers`() = runBlocking {
        val first = opened()
        assertNull("until they're known", first.earned.value)
        service.built = out.moving(plant, spot)
        service.earned = listOf(plant, cat)
        first.load()
        assertEquals(service.built, first.look.value)
        assertEquals(listOf(plant, cat), first.earned.value)
        service.before = { throw BackendError(null, "offline", "") }
        val next = opened()
        assertEquals(service.built, next.look.value)
        assertNull(next.earned.value)
    }

    @Test fun `a look kept before there were keepsakes still opens`() = runBlocking {
        copies.write(ME, "shelf-look", ListSerializer(String.serializer()), listOf("oak", "wood", "thin"))
        assertEquals(ShelfLook(ShelfStyle.Oak, ShelfBack.Wood, ShelfEdge.Thin), opened().look.value)
    }

    @Test fun `one you move stands there at once`() = runBlocking {
        val looks = set()
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        val moving = async { looks.move(plant, spot) }
        yield()
        assertEquals(out.moving(plant, spot), looks.look.value)
        answered.complete(Unit)
        assertEquals(Outcome.Saved, moving.await())
        assertEquals(out.moving(plant, spot), looks.look.value)
        assertEquals(looks.look.value, service.built)
        assertEquals("kept for the next time", looks.look.value, opened().look.value)
    }

    @Test fun `one that can't be moved goes back, and so does one that can't be put away`() = runBlocking {
        val looks = set()
        service.before = { if (!it.startsWith("bookcase")) throw BackendError(500, "x", "No") }
        assertEquals("Couldn't move the plant. Try again.", (looks.move(plant, spot) as Outcome.Failed).words)
        assertEquals("Couldn't move the cat. Try again.", (looks.move(cat, null) as Outcome.Failed).words)
        assertEquals("Couldn't put the cat away. Try again.", (looks.putAway(cat) as Outcome.Failed).words)
        assertEquals("the cat is the first again", out, looks.look.value)
    }

    @Test fun `when only the answer was lost, the account is asked`() = runBlocking {
        val looks = set()
        service.after = { if (it != "bookcase") throw BackendError(null, "lost", "") }
        assertEquals(Outcome.Saved, looks.move(plant, spot))
        assertEquals(Outcome.Saved, looks.putAway(cat))
        assertEquals(out.moving(plant, spot).copy(keepsakes = listOf(plant, Keepsake.Mug)), looks.look.value)
        service.before = { if (it != "bookcase") throw BackendError(null, "lost", "") }
        assertTrue(looks.move(plant, null) is Outcome.Failed)
        assertEquals(spot, looks.look.value.spots[plant])
    }

    @Test fun `two moves, a style and one put away all count`() = runBlocking {
        val looks = set()
        val answered = CompletableDeferred<Unit>()
        service.before = { answered.await() }
        val all = listOf(async { looks.move(plant, spot) }, async { looks.move(plant, KeepsakeSpot("want")) }, async { looks.putAway(cat) })
        yield()
        looks.pick(ShelfStyle.Glass)
        val last = out.moving(plant, KeepsakeSpot("want")).copy(style = ShelfStyle.Glass, keepsakes = listOf(plant, Keepsake.Mug))
        assertEquals(last, looks.look.value)
        answered.complete(Unit)
        assertEquals(List(3) { Outcome.Saved }, all.map { it.await() })
        assertEquals(last, looks.look.value)
        assertEquals(last, service.built)
    }

    @Test fun `the first of two moves failing doesn't undo the second`() = runBlocking {
        val looks = set()
        val answered = CompletableDeferred<Unit>()
        service.before = {
            answered.await()
            if (spot.before!! in it) throw BackendError(500, "x", "No")
        }
        val first = async { looks.move(plant, spot) }
        val second = async { looks.move(plant, KeepsakeSpot("want")) }
        yield()
        answered.complete(Unit)
        assertTrue(first.await() is Outcome.Failed)
        assertEquals(Outcome.Saved, second.await())
        assertEquals(KeepsakeSpot("want"), looks.look.value.spots[plant])
    }

    @Test fun `saving the look leaves where they stand, and them too unless you changed them`() = runBlocking {
        val looks = set()
        service.built = service.built.moving(plant, spot)
        looks.move(cat, KeepsakeSpot("reading"))
        assertEquals(Outcome.Saved, looks.save(walnut))
        assertEquals(out.keepsakes, looks.look.value.keepsakes)
        assertEquals(KeepsakeSpot("reading"), looks.look.value.spots[cat])
        service.after = { if (it != "bookcase") throw BackendError(null, "lost", "") }
        assertEquals("only the answer was lost", Outcome.Saved, looks.save(walnut.copy(keepsakes = listOf(plant)), before = out.keepsakes))
        assertEquals(listOf(plant), looks.look.value.keepsakes)
        assertEquals(listOf(plant), service.built.keepsakes)
    }

    @Test fun `what another phone set out or put away meanwhile stays so`() = runBlocking {
        val looks = set()
        service.built = service.built.copy(keepsakes = listOf(plant, Keepsake.Mug, Keepsake.Candle))
        service.earned = Keepsake.entries
        looks.load()
        service.built = service.built.copy(keepsakes = listOf(plant, Keepsake.Candle, Keepsake.Globe))
        assertEquals(Outcome.Saved, looks.save(walnut.copy(keepsakes = listOf(plant, Keepsake.Mug, cat)), before = listOf(plant, Keepsake.Mug, Keepsake.Candle)))
        assertEquals(listOf(plant, cat, Keepsake.Globe), service.built.keepsakes)
        assertEquals(service.built, looks.look.value)
        service.after = { if (it != "bookcase") throw BackendError(null, "lost", "") }
        service.built = service.built.copy(keepsakes = listOf(plant, cat, Keepsake.Tome))
        assertEquals("only the answer was lost", Outcome.Saved, looks.save(walnut.copy(keepsakes = listOf(cat)), before = listOf(plant, cat, Keepsake.Globe)))
        assertEquals(listOf(cat, Keepsake.Tome), looks.look.value.keepsakes)
        service.before = { if (it != "bookcase") throw BackendError(null, "lost", "") }
        assertTrue("it never came", looks.save(walnut.copy(keepsakes = emptyList()), before = listOf(cat, Keepsake.Tome)) is Outcome.Failed)
        assertEquals(listOf(cat, Keepsake.Tome), looks.look.value.keepsakes)
    }

    // Set out from its stamp

    @Test fun `sets one out and leaves the others`() = runBlocking {
        val looks = set()
        val had = looks.look.value
        val before = looks.wholes.value
        assertEquals(Outcome.Saved, looks.setOut(Keepsake.Tome))
        assertEquals(had.copy(keepsakes = had.keepsakes + Keepsake.Tome), looks.look.value)
        assertEquals(looks.look.value.keepsakes, service.built.keepsakes)
        assertEquals("your page has it too", before + 1, looks.wholes.value)
        looks.putAway(Keepsake.Tome)
        assertEquals("and again once it's away", before + 2, looks.wholes.value)
        service.asked.clear()
        assertEquals("it's out already", Outcome.Saved, looks.setOut(had.keepsakes.first()))
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `an eighth waits until one is put away`() = runBlocking {
        service.built = walnut.copy(keepsakes = Keepsake.entries.take(7))
        val looks = opened().apply { load() }
        assertEquals(Outcome.Failed("You can set out 7 keepsakes. Put one away first."), looks.setOut(Keepsake.Tome))
        assertEquals(emptyList<String>(), sent)
    }

    @Test fun `one that can't be set out isn't there, and says so`() = runBlocking {
        val looks = set()
        val had = looks.look.value
        service.before = { if (it.startsWith("save")) throw BackendError(500, "x", "No") }
        assertEquals(Outcome.Failed("Couldn't change your keepsakes. Try again."), looks.setOut(Keepsake.Tome))
        assertEquals(had, looks.look.value)
        service.before = { throw BackendError(null, "offline", "") }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), looks.setOut(Keepsake.Tome))
    }

    @Test fun `leaving while one moves doesn't stop it, and a failure is told`() = runBlocking {
        val looks = set()
        val answered = CompletableDeferred<Unit>()
        service.before = {
            answered.await()
            throw BackendError(500, "x", "No")
        }
        val moving = async { looks.move(plant, spot) }
        yield()
        moving.cancel()
        assertNull(notes.now.value)
        answered.complete(Unit)
        yield()
        assertEquals("Couldn't move the plant. Try again.", notes.now.value?.text)
        assertEquals(out, looks.look.value)
    }
}
