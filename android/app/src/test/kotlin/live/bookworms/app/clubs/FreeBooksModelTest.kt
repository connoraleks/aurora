package live.bookworms.app.clubs

import androidx.compose.runtime.key
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.Notes
import live.bookworms.app.search.Looking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Looking for a free book and putting it in the club's library. */
class FreeBooksModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withLibrary()
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val club by lazy { main.kept(ClubModel(service, main.kept(ClubStore(service, copies, ME, notes) { NOON }), copies, ME, "tide") { ZoneOffset.UTC }) }
    private val library by lazy { main.kept(ClubLibraryModel(service, club, main.kept(FriendStore(service, copies, ME, notes) { NOON }), "tide", ME, notes)) }
    private val finder by lazy { main.kept(FreeBooksModel(library)) }
    private val now get() = finder.now.value

    private fun opened(work: suspend () -> Unit) = runBlocking {
        library.load()
        service.asked.clear()
        work()
    }

    private fun looks() = service.asked.filter { it.startsWith("freeBooks") }
    private fun titles() = now.books.map { it.title }
    private fun free(title: String) = service.freeBooks.first { it.title == title }
    private fun look(words: String) {
        finder.look(words)
        main.after(400)
    }

    @Test fun `starts with a few classics, asked for once`() = opened {
        finder.look("")
        assertEquals(listOf("Frankenstein", "Dracula", "Emma"), titles())
        look("dra")
        look(" ")
        finder.look("")
        assertEquals(listOf("Frankenstein", "Dracula", "Emma"), titles())
        assertEquals(listOf("freeBooks tide ''", "freeBooks tide 'dra'"), looks())
    }

    @Test fun `asks once you stop typing`() = opened {
        finder.look("")
        for (typed in listOf("d", "dr", "dra", "drac ")) {
            finder.look(typed)
            main.after(200)
        }
        assertEquals(Looking.Loading, now.are)
        assertEquals(listOf("freeBooks tide ''"), looks())
        main.after(200)
        assertEquals(listOf("freeBooks tide ''", "freeBooks tide 'drac'"), looks())
        assertEquals(listOf("Dracula", "Dracula's Guest"), titles())
        assertEquals(Looking.Done, now.are)
        look("drac")
        assertEquals("known already", 2, looks().size)
    }

    @Test fun `an answer to older words is dropped`() = opened {
        val late = CompletableDeferred<Unit>()
        service.after = { if (it == "freeBooks tide 'dra'") late.await() }
        look("dra")
        look("fra")
        assertEquals(listOf("Frankenstein"), titles())
        late.complete(Unit)
        assertEquals(listOf("Frankenstein"), titles())
    }

    @Test fun `what was found before stays while it fits`() = opened {
        look("dra")
        finder.look("dracula's")
        assertEquals(listOf("Dracula's Guest"), titles())
        finder.look("emma")
        assertEquals(emptyList<String>(), titles())
        assertEquals(Looking.Loading, now.are)
    }

    @Test fun `says in whose words it can't, and asks again`() = opened {
        service.before = { throw BackendError(503, "website", "no", forReader = "The free libraries are down.") }
        finder.look("")
        assertEquals("The free libraries are down.", now.why)
        service.before = { throw BackendError(503, "website", "") }
        look("dra")
        assertEquals("The free libraries aren't answering right now. Try again in a minute.", now.why)
        assertEquals(Looking.Failed, now.are)
        service.before = { throw BackendError(null, "offline", "") }
        finder.again()
        main.after(400)
        assertEquals("You're offline. Check your connection and try again.", now.why)
        service.before = {}
        finder.again()
        main.after(400)
        assertNull(now.why)
        assertEquals(listOf("Dracula", "Dracula's Guest"), titles())
    }

    @Test fun `adds two at the same time and each once`() = opened {
        finder.look("")
        val wait = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addTo")) wait.await() }
        for (title in listOf("Dracula", "Emma", "Dracula")) finder.add(free(title))
        assertEquals(setOf(free("Dracula").key, free("Emma").key), now.busy)
        wait.complete(Unit)
        assertEquals(emptySet<String>(), now.busy)
        assertEquals(setOf(free("Dracula").key, free("Emma").key), now.added)
        finder.add(free("Emma"))
        assertEquals(2, service.asked.count { it.startsWith("addTo") })
        assertEquals("they stay in their places", listOf("Frankenstein", "Dracula", "Emma"), titles())
    }

    @Test fun `a refusal is kept with its book`() = opened {
        finder.look("")
        service.before = { if (it.startsWith("addTo")) throw BackendError(422, "website", "no", forReader = "The club library is full. Remove a book to add another.") }
        finder.add(free("Emma"))
        assertEquals(mapOf("b-Emma" to "The club library is full. Remove a book to add another."), now.refused)
        assertEquals(emptySet<String>(), now.added)
        service.before = {}
        finder.add(free("Emma"))
        assertEquals(emptyMap<String, String>(), now.refused)
        assertEquals(setOf("b-Emma"), now.added)
    }

    @Test fun `closing forgets what was found, and a refusal after it is told`() = opened {
        look("dra")
        val wait = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("addTo")) {
                wait.await()
                throw BackendError(422, "website", "no", forReader = "The club library is full. Remove a book to add another.")
            }
        }
        finder.add(free("Dracula"))
        finder.left()
        assertEquals(FreeNow(), now)
        wait.complete(Unit)
        assertEquals("The club library is full. Remove a book to add another.", notes.now.value?.text)
        assertEquals(FreeNow(), now)
        finder.look("")
        assertEquals(2, looks().size)
    }
}
