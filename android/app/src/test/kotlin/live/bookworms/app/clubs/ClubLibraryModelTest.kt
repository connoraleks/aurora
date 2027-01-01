package live.bookworms.app.clubs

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
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** A club's library: who is where in it, and that a book goes in and out once. */
class ClubLibraryModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withLibrary()
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private val club by lazy { main.kept(ClubModel(service, clubs, copies, ME, "tide") { ZoneOffset.UTC }) }
    private fun model() = main.kept(ClubLibraryModel(service, club, friends, "tide", ME, notes))
    private val lost = BackendError(null, "offline", "")
    private val slow = BackendError(504, "timeout", "")
    private val broken = BackendError(500, "XX000", "no")

    private fun opened(work: suspend (ClubLibraryModel) -> Unit) = runBlocking {
        clubs.load()
        val model = model().apply { load() }
        service.asked.clear()
        work(model)
    }

    private val ClubLibraryModel.titles get() = page.value.free?.map { it.book.title }
    private val ClubLibraryModel.moby get() = page.value.free!!.first { it.book.id == "b-moby" }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw slow } }
    private fun free(title: String) = service.freeBooks.first { it.title == title }
    private fun role(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role) }
    }
    private fun taken(id: String) { service.libraries += "tide" to service.libraries.getValue("tide").filter { it.book.id != id } }

    @Test fun `knows its books and who reads them`() = runBlocking {
        clubs.load()
        val model = model().apply { load() }
        assertEquals(listOf("The Secret Garden", "Moby-Dick", "Walden"), model.titles)
        assertEquals("of the club's own books too, and not of yours, which your library knows", listOf("libraryCopies [salt, b-clock, b-garden, b-moby, b-walden] [ana, leo, left]"), asked("libraryCopies"))
        assertEquals(listOf("Leo Park", "Ana Reyes", "Former member"), model.page.value.readers("b-moby"))
        assertEquals(emptyList<String>(), model.page.value.readers("b-walden"))
        assertNull(model.page.value.old)
    }

    @Test fun `puts your own place among the others'`() = opened { model ->
        val walden = ofBook(WALDEN, "finished", 100.0, rating = 9)
        assertEquals(listOf(ME to "Finished", "leo" to "Finished"), model.page.value.places("b-walden", walden, ME).map { it.userId to ClubLibrary.placeText(it) })
        assertEquals(listOf("ana" to "71%", ME to "41%"), model.page.value.places("salt", ofBook(ROAD, "reading", 41.0), ME).map { it.userId to ClubLibrary.placeText(it) })
        assertEquals("what you only want to read is no place", listOf("leo"), model.page.value.places("b-walden", ofBook(WALDEN, "want_to_read"), ME).map { it.userId })
    }

    @Test fun `who you blocked and who left are in none of it, at once`() = opened { model ->
        service.blockedIds += "ana"
        friends.load()
        assertEquals(listOf("Leo Park", "Former member"), model.page.value.readers("b-moby"))
        assertEquals(setOf("leo", "left"), model.page.value.others.keys)
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(members = club.members.filter { it.userId != "left" }) }
        club.load()
        assertEquals(listOf("Leo Park"), model.page.value.readers("b-moby"))
        service.asked.clear()
        model.load()
        assertEquals(listOf("libraryCopies [salt, b-clock, b-garden, b-moby, b-walden] [leo]"), asked("libraryCopies"))
    }

    @Test fun `what can't be asked stays as it was`() = opened { model ->
        fails("clubLibrary", lost)
        model.load()
        assertEquals(3 to Old.Offline, model.page.value.free?.size to model.page.value.old)
        val fresh = model().apply { load() }
        assertEquals(null to Old.Offline, fresh.page.value.free to fresh.page.value.old)
        service.before = {}
        fresh.load()
        assertEquals(3 to null, fresh.page.value.free?.size to fresh.page.value.old)
        fails("libraryCopies", broken)
        fresh.load()
        assertEquals("the books are here, so nothing is out of date", 3 to null, fresh.page.value.readers("b-moby").size to fresh.page.value.old)
        val other = model().apply { load() }
        assertEquals("nobody could say who is where", 3 to null, other.page.value.free?.size to other.page.value.copies)
    }

    @Test fun `an older answer doesn't take a newer one's place`() = opened { model ->
        val late = CompletableDeferred<Unit>()
        var first = true
        service.after = { if (it.startsWith("clubLibrary") && first) { first = false; late.await() } }
        main.launch { model.load() }
        taken("b-moby")
        model.load()
        late.complete(Unit)
        assertEquals(listOf("The Secret Garden", "Walden"), model.titles)
    }

    @Test fun `takes one off`() = opened { model ->
        assertEquals(Outcome.Saved, model.remove(model.moby))
        assertEquals(listOf("The Secret Garden", "Walden"), model.titles)
        assertEquals(listOf("removeFromLibrary tide b-moby"), asked("remove"))
    }

    @Test fun `one that's off already is off, whoever did it`() = opened { model ->
        val moby = model.moby
        taken("b-moby")
        assertEquals(Outcome.Saved, model.remove(moby))
        assertEquals(listOf("The Secret Garden", "Walden"), model.titles)
    }

    @Test fun `looks when the answer got lost`() = opened { model ->
        loses("remove")
        assertEquals(Outcome.Saved, model.remove(model.moby))
        assertEquals(listOf("The Secret Garden", "Walden"), model.titles)
        service.after = {}
        fails("remove", slow)
        assertEquals(Outcome.Failed("Couldn't remove that book. Try again."), model.remove(model.page.value.free!!.first()))
        service.before = { throw lost }
        assertEquals(Outcome.Failed("You're offline. Check your connection and try again."), model.remove(model.page.value.free!!.first()))
        assertEquals(listOf("The Secret Garden", "Walden"), model.titles)
    }

    @Test fun `says who may take one off`() = opened { model ->
        role(ClubRole.Member)
        assertEquals(Outcome.Failed("Only whoever added a book or an admin can remove it."), model.remove(model.moby))
        assertEquals(Outcome.Saved, model.remove(model.page.value.free!!.first()))
    }

    @Test fun `adds one from the catalog and one that's new to it`() = opened { model ->
        assertEquals(Outcome.Saved, model.add(free("Frankenstein")))
        assertEquals(Outcome.Saved, model.add(free("Dracula")))
        assertEquals(listOf("Dracula", "Frankenstein", "The Secret Garden", "Moby-Dick", "Walden"), model.titles)
    }

    @Test fun `who's reading it already is there with it`() = opened { model ->
        service.clubCopies += listOf(ClubLibrary.Copy("leo", "b-frank", "reading", 40.0, null), ClubLibrary.Copy("leo", "b-new-4", "reading", 5.0, null))
        model.add(free("Frankenstein"))
        assertEquals(listOf("Leo Park"), model.page.value.readers("b-frank"))
        loses("add")
        model.add(free("Dracula"))
        assertEquals("also after a lost answer", listOf("Leo Park"), model.page.value.readers("b-new-4"))
    }

    @Test fun `it's added also when nobody could say what's there then`() = opened { model ->
        fails("clubLibrary", lost)
        assertEquals(Outcome.Saved, model.add(free("Frankenstein")))
        assertEquals(listOf("The Secret Garden", "Moby-Dick", "Walden"), model.titles)
    }

    @Test fun `a lost answer about a new one is looked up`() = opened { model ->
        loses("add")
        assertEquals(Outcome.Saved, model.add(free("Frankenstein")))
        assertEquals(Outcome.Saved, model.add(free("Dracula")))
        service.after = {}
        fails("add", slow)
        assertEquals(Outcome.Failed("That didn't work. Try again in a moment."), model.add(free("Dracula's Guest")))
        assertEquals("it's there from before", Outcome.Saved, model.add(free("Dracula")))
        taken("b-frank")
        assertEquals(Outcome.Failed("That didn't work. Try again in a moment."), model.add(free("Frankenstein")))
    }

    @Test fun `says why in the website's words`() = opened { model ->
        fails("add", BackendError(422, "website", "no", forReader = "The club library is full. Remove a book to add another."))
        assertEquals(Outcome.Failed("The club library is full. Remove a book to add another."), model.add(free("Dracula")))
        fails("add", lost)
        assertEquals(Outcome.Failed("You're offline. Check your connection and try again."), model.add(free("Dracula")))
    }

    @Test fun `two at a time, and the same one once`() = opened { model ->
        val wait = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("add")) wait.await() }
        val outcomes = mutableListOf<Outcome>()
        main.launch { outcomes += model.add(free("Dracula")) }
        assertEquals(Outcome.Busy, model.add(free("Dracula")))
        main.launch { outcomes += model.add(free("Frankenstein")) }
        wait.complete(Unit)
        assertEquals(listOf<Outcome>(Outcome.Saved, Outcome.Saved), outcomes)
        assertEquals(2, asked("add").size)
        assertEquals(5, model.titles?.size)
    }

    @Test fun `nothing of it stays once you're out of the club`() = opened { model ->
        val moby = model.moby
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = service.clubPages - "tide"
        model.remove(moby)
        assertEquals(KnownLibrary(), model.page.value)
    }
}
