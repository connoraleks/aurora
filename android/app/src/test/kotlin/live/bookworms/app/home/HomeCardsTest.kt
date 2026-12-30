package live.bookworms.app.home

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
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.HomeCard
import live.bookworms.rules.HomeOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class HomeCardsTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private fun opened(who: String = ME) = main.kept(HomeCards(service, copies, who, notes))
    private val mine = HomeOrder().placing(listOf(HomeCard.Next, HomeCard.Current, HomeCard.Week, HomeCard.Also)).showing(HomeCard.Week, false)
    private val sent get() = service.asked.filter { it.startsWith("save") }
    private val failed = Outcome.Failed("Couldn't save your Home. Check your connection and try again.")

    @Test fun `your account's, and last time's before it answers`() = runBlocking {
        service.home = mine
        val first = opened()
        assertEquals("the usual one until it's known", HomeOrder(), first.order.value)
        assertFalse(first.known.value)
        first.load()
        assertEquals(mine, first.order.value)
        assertTrue(first.known.value)
        service.before = { throw BackendError(null, "offline", "") }
        val next = opened()
        assertEquals(mine, next.order.value)
        next.load()
        assertEquals(mine, next.order.value)
        assertTrue(next.known.value)
        assertEquals("not someone else's", HomeOrder(), opened("someone else").order.value)
    }

    @Test fun `what can't be asked stays unknown`() = runBlocking {
        service.before = { throw BackendError(null, "offline", "") }
        val home = opened().apply { load() }
        assertEquals(HomeOrder(), home.order.value)
        assertFalse(home.known.value)
    }

    @Test fun `it changes once it's saved, and is kept`() = runBlocking {
        val home = opened().apply { load() }
        val answered = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("save")) answered.await() }
        val saving = async { home.save(mine) }
        while (sent.isEmpty()) yield()
        assertEquals(HomeOrder(), home.order.value)
        assertEquals("twice does it once", Outcome.Busy, home.save(mine))
        answered.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals(mine, home.order.value)
        assertEquals(listOf("saveHomeOrder next,league,friends,current,week,clubs,also|week"), sent)
        assertEquals(mine, opened().order.value)
    }

    @Test fun `one that isn't saved leaves Home as it was`() = runBlocking {
        val home = opened().apply { load() }
        service.before = { throw BackendError(null, "offline", "") }
        assertEquals(failed, home.save(mine))
        assertEquals(HomeOrder(), home.order.value)
        service.before = {}
        assertEquals(Outcome.Saved, home.save(mine))
    }

    @Test fun `what this phone doesn't show stays as it is on your account by now`() = runBlocking {
        val home = opened().apply { load() }
        // Meanwhile, on the iPhone.
        service.home = HomeOrder.of(listOf("clubs", "current", "week", "friends", "also", "next", "league"), listOf("league", "also"))
        assertEquals(Outcome.Saved, home.save(mine))
        assertEquals(HomeOrder.of(listOf("clubs", "next", "current", "friends", "week", "also", "league"), listOf("league", "week")), service.home)
        assertEquals(service.home, home.order.value)
    }

    @Test fun `the usual Home is that for every card`() = runBlocking {
        service.home = HomeOrder.of(listOf("clubs", "current"), listOf("league"))
        val home = opened().apply { load() }
        assertEquals(Outcome.Saved, home.save(HomeOrder(), all = true))
        assertEquals(HomeOrder(), service.home)
    }

    @Test fun `saved after all when only the answer was lost`() = runBlocking {
        val home = opened().apply { load() }
        service.after = { if (it.startsWith("save")) throw BackendError(null, "lost", "") }
        assertEquals(Outcome.Saved, home.save(mine))
        assertEquals(mine, home.order.value)
    }

    @Test fun `an answer from before you saved doesn't put it back`() = runBlocking {
        val home = opened().apply { load() }
        val answer = CompletableDeferred<Unit>()
        var late = false
        service.after = {
            if (it == "homeOrder" && !late) {
                late = true
                answer.await()
            }
        }
        val asking = async { home.load() }
        while (service.asked.count { it == "homeOrder" } < 2) yield()
        assertEquals(Outcome.Saved, home.save(mine))
        answer.complete(Unit)
        asking.await()
        assertEquals(mine, home.order.value)
    }
}
