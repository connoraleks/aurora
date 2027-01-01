package live.bookworms.app.clubs

import java.io.File
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.discover.Dismissals
import live.bookworms.app.discover.SeenSuggestions
import live.bookworms.app.discover.SuggestionParts
import live.bookworms.app.discover.Tastes
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.MyShelves
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** A club's wishlists: whose lists and wishes count, that yours is brought as the database has it, and what wanting a book does to them. */
class WishlistsModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withWishes()
    private val notes = Notes()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val shelf by lazy { main.kept(ShelfModel(service, copies, ME) { 0L }) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private val club by lazy { main.kept(ClubModel(service, clubs, copies, ME, "tide") { ZoneOffset.UTC }) }
    private val shelves by lazy { main.kept(MyShelves(service, shelf.books, { shelf.refresh() }, copies, ME, notes)) }
    private val parts by lazy {
        val adding = main.kept(Adding(service, shelf, main.kept(BookActions(service, shelf, notes, today = { "2026-12-31" })), today = { "2026-12-31" }))
        SuggestionParts(shelf, adding, main.kept(Dismissals(service, notes)), main.kept(Tastes(service, notes)), SeenSuggestions(copies, ME), notes, main.kept(OpenVotes(service, adding, ME, notes)))
    }
    private var minutes = 0L
    private val model by lazy { main.kept(WishlistsModel(service, club, friends, "tide", ME, parts, shelves) { minutes * 60_000 }) }
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val no = BackendError(403, ClubCareBackend.NOT_YOURS, "no")

    private fun opened(yours: BroughtList? = null, work: suspend (WishlistsModel) -> Unit) = runBlocking {
        service.withWishes(yours)
        friends.load()
        clubs.load()
        model.load()
        service.asked.clear()
        work(model)
    }

    private val lists get() = model.page.value.lists
    private val yours get() = model.page.value.yours
    private val wishes get() = model.page.value.wishes?.map { it.book.title to it.wantedBy.size }
    private val others get() = model.others.now.value.rows?.map { row -> row.title to row.items.map { it.candidate.title } }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun failed(words: String) = Outcome.Failed(words)
    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw slow } }
    private fun out() {
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages -= "tide"
    }
    private fun leaves(id: String) { service.clubPages += "tide" to service.clubPages.getValue("tide").let { it.copy(members = it.members.filter { one -> one.userId != id }) } }
    private suspend fun want(title: String) = model.others.want(model.others.now.value.rows!!.flatMap { it.items }.first { it.candidate.title == title })

    private val both = listOf("Piranesi" to 2, "Hild" to 2, "Persuasion" to 2)

    @Test fun `only who is in the club counts`() = opened {
        assertEquals(listOf("ana", "leo"), lists?.map { it.userId })
        assertEquals("nobody but Leo wants Icebound now", both, wishes)
        assertNull(yours)
        leaves("leo")
        model.load()
        assertEquals(listOf("ana") to emptyList<Any>(), lists?.map { it.userId } to wishes)
    }

    @Test fun `whoever you blocked isn't on it from then on, and what the others want is asked again`() = opened(BroughtList(ME)) {
        assertEquals(listOf("Piranesi" to 3, "Hild" to 2, "Persuasion" to 2), wishes)
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("othersWishes")) held.await() }
        friends.block(service.somebody("leo"))
        assertEquals(listOf("ana", ME) to listOf("Piranesi" to 2), lists?.map { it.userId } to wishes)
        assertNull("what Leo wants goes at once", others)
        service.othersWishes = service.othersWishes.copy(rows = service.othersWishes.rows.take(2))
        held.complete(Unit)
        assertEquals(listOf("You might like these", "Ana Reyes wants to read"), others?.map { it.first })
    }

    @Test fun `what the others want is asked once, and again after an hour, when a list changed or when you ask for it`() = opened {
        model.load()
        assertEquals(0, asked("othersWishes").size)
        minutes = 61
        model.load()
        assertEquals(1, asked("othersWishes").size)
        service.brought += "tide" to listOf(BroughtList("ana", "s-ana"), BroughtList("leo", "s-leo"))
        model.load()
        assertEquals(2, asked("othersWishes").size)
        model.load(anew = true)
        assertEquals(3, asked("othersWishes").size)
    }

    @Test fun `two people by one name don't hide each other's books`() = opened {
        service.othersWishes = service.othersWishes.let { all -> all.copy(rows = all.rows.map { it.copy(title = "Sam wants to read") }.drop(1)) }
        model.load(anew = true)
        assertEquals(listOf("Sam wants to read" to listOf("Matrix", "Circe", "Dune")), others)
    }

    @Test fun `what can't be asked stays as it was`() = opened {
        fails("wishesInCommon", lost)
        model.load()
        assertEquals(both to Old.Offline, wishes to model.page.value.old)
        fails("broughtLists", broken)
        model.load()
        assertEquals(2 to Old.Failed, lists?.size to model.page.value.old)
        service.before = {}
        model.load()
        assertNull(model.page.value.old)
    }

    @Test fun `nothing is known until it came`() = runBlocking {
        clubs.load()
        fails("broughtLists", broken)
        model.load()
        assertNull("they aren't none", lists)
        assertEquals(both to Old.Failed, wishes to model.page.value.old)
    }

    @Test fun `bringing a list, another instead, and none again`() = opened {
        assertEquals(Outcome.Saved, model.bring(null))
        assertEquals(BroughtList(ME), yours)
        assertEquals("what you share is asked again", 1, asked("wishesInCommon").size)
        assertEquals(Outcome.Saved, model.bring("s-sea"))
        assertEquals(BroughtList(ME, "s-sea"), yours)
        assertEquals(3, lists?.size)
        assertEquals(Outcome.Saved, model.stop())
        assertNull(yours)
        assertEquals(listOf("bringList tide null", "bringList tide s-sea", "stopBringing tide"), asked("bringList") + asked("stop"))
        assertEquals("yours isn't in what the others want", 0, asked("othersWishes").size)
        assertEquals(listOf("ana", "leo", "elsewhere"), service.brought["tide"]?.map { it.userId })
    }

    @Test fun `it looks brought only once it is, and a second tap does nothing`() = opened {
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("bringList")) held.await() }
        main.launch { model.bring(null) }
        assertNull(yours)
        assertEquals(Outcome.Busy, model.bring("s-sea"))
        assertEquals(Outcome.Busy, model.stop())
        held.complete(Unit)
        assertEquals(BroughtList(ME), yours)
        assertEquals(listOf("bringList tide null"), asked("bringList"))
    }

    @Test fun `what isn't saved is said`() = opened(BroughtList(ME)) {
        fails("bringList", broken)
        assertEquals(failed("Couldn't share that list with the club. Try again."), model.bring("s-sea"))
        fails("stopBringing", broken)
        assertEquals(failed("Couldn't stop bringing your list. Try again."), model.stop())
        service.before = { throw lost }
        assertEquals(failed(BookActions.OFFLINE), model.bring("s-sea"))
        assertEquals(failed(BookActions.OFFLINE), model.stop())
        assertEquals(BroughtList(ME), yours)
    }

    @Test fun `an answer that got lost is looked up`() = opened {
        loses("bringList")
        assertEquals(Outcome.Saved, model.bring("s-sea"))
        assertEquals(BroughtList(ME, "s-sea"), yours)
        loses("stopBringing")
        assertEquals(Outcome.Saved, model.stop())
        assertNull(yours)
    }

    @Test fun `a shelf that's gone can't be brought`() = opened {
        service.mine = service.mine.filter { it.id != "s-sea" }
        fails("bringList", no)
        assertEquals(failed("That shelf isn't there anymore."), model.bring("s-sea"))
        assertEquals("and isn't offered again", listOf("s-gift"), shelves.all.value?.map { it.id })
        assertEquals("the club refused it for another reason", failed("Couldn't share that list with the club. Try again."), model.bring("s-gift"))
    }

    @Test fun `out of the club nothing of it is left`() = opened(BroughtList(ME)) {
        out()
        fails("stopBringing", no)
        assertEquals("the page says so itself", Outcome.Saved, model.stop())
        assertEquals(KnownWishlists(), model.page.value)
        assertNull(others)
    }

    @Test fun `a book you want from there counts in the club too`() = opened(BroughtList(ME, "s-sea")) {
        service.after = { if (it.startsWith("putOnClubWishlist")) service.wishes += "tide" to service.wishes.getValue("tide").take(1) }
        assertEquals(Outcome.Saved, want("Circe"))
        assertEquals(listOf("putOnClubWishlist tide b-circe"), asked("putOnClubWishlist"))
        assertEquals(listOf("Piranesi" to 3), wishes)
        assertEquals("the shelf has it now", 1, asked("shelves").size)
        assertNull(notes.now.value)
        assertEquals("want_to_read", shelf.byBook("b-circe")?.status)
    }

    @Test fun `a book that only got on Want to read stays there, and that's said`() = opened(BroughtList(ME, "s-sea")) {
        fails("putOnClubWishlist", broken)
        assertEquals(Outcome.Saved, want("Circe"))
        assertEquals("It's on Want to read, but not on the shelf you brought. Pick that under “Add to shelf…”.", notes.now.value?.text)
        assertEquals("want_to_read", shelf.byBook("b-circe")?.status)
    }

    @Test fun `with Want to read brought, it counts by itself`() = opened(BroughtList(ME)) {
        fails("putOnClubWishlist", broken)
        assertEquals(Outcome.Saved, want("Circe"))
        assertNull(notes.now.value)
        assertEquals(1, asked("wishesInCommon").size)
    }

    @Test fun `a lost answer about the shelf is looked up before anything is said`() = opened(BroughtList(ME, "s-sea")) {
        service.after = {
            if (it.startsWith("putOnClubWishlist")) {
                service.mine = service.mine.map { one -> if (one.id == "s-sea") one.copy(books = one.books + shelf.byBook("b-circe")!!.id) else one }
                throw slow
            }
        }
        assertEquals(Outcome.Saved, want("Circe"))
        assertNull(notes.now.value)
    }

    @Test fun `a book that isn't saved changes nothing in the club`() = opened(BroughtList(ME)) {
        fails("shelve", broken)
        assertFalse(want("Circe") == Outcome.Saved)
        assertEquals(emptyList<String>(), asked("putOnClubWishlist"))
    }
}
