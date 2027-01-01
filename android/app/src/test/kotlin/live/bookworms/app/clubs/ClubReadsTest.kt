package live.bookworms.app.clubs

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubRole
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What the club reads, changed by who looks after it: one book at a time, and only what they were asked about. */
class ClubReadsTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val emma = ClubBook("cb-emma", SpaceBook("emma", "Emma"), current = false)
    private val dune = ClubBook("cb-dune", SpaceBook("dune", "Dune"), current = false, finishBy = "2026-06-01")
    private val service = FakeBackend().withClubs().apply { tide { it.copy(books = it.books + listOf(emma, dune)) } }
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val store by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val notYours = BackendError(403, ClubCareBackend.NOT_YOURS, "only club admins can start a book")

    private fun FakeBackend.tide(change: (Club) -> Club) {
        clubPages = clubPages + ("tide" to change(clubPages.getValue("tide")))
    }

    private fun opened(work: suspend (ClubReads) -> Unit) = runBlocking {
        store.load()
        val page = main.kept(ClubModel(service, store, copies, ME, "tide")).apply { load() }
        service.asked.clear()
        work(main.kept(ClubReads(service, store, page, "tide", notes) { "2026-12-31" }))
    }

    private val ClubReads.club get() = page.page.value.club!!
    private val ClubReads.now get() = club.current?.book?.title
    private val ClubReads.next get() = club.upNext.map { it.book.title }
    private val ClubReads.done get() = club.finished.map { it.book.title }
    private fun failed(words: String) = Outcome.Failed(words)
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }

    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw slow }
    }

    private fun youAre(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.tide { club -> club.copy(role = role, members = club.members.map { if (it.userId == ME) it.copy(role = role) else it }) }
    }

    @Test fun `starting one ends the other, with its day, here and on your clubs`() = opened { reads ->
        assertEquals(Outcome.Saved, reads.start(emma, over = "cb-salt", day = "2027-01-28"))
        assertEquals(listOf("startClubBook cb-emma 2027-01-28"), asked("startClubBook"))
        assertEquals("Emma", reads.now)
        assertEquals("2027-01-28", reads.club.current?.finishBy)
        assertEquals(listOf("Dune"), reads.next)
        assertEquals("The Salt Road", reads.done.first())
        assertTrue("its card tells it too", "clubCards" in service.asked)
    }

    @Test fun `it's on every page of the club at once, also when the club can't be asked again`() = opened { reads ->
        var saved = false
        service.after = { if (it.startsWith("startClubBook")) saved = true }
        service.before = { if (saved) throw lost }
        assertEquals(Outcome.Saved, reads.start(emma, over = "cb-salt", day = null))
        assertEquals("Emma", reads.now)
        assertEquals(listOf("Dune"), reads.next)
        assertEquals("The Salt Road", reads.done.first())
        assertNull("nobody's place in the book before", reads.page.page.value.places)
    }

    @Test fun `nothing is replaced that the question didn't name`() = opened { reads ->
        service.tide { it.copy(books = listOf(dune.copy(current = true), emma), finished = it.books.filter(ClubBook::current).map { book -> book.copy(current = false) } + it.finished) }
        assertEquals(failed("The club is reading Dune now. Try again."), reads.start(emma, over = "cb-salt", day = null))
        assertEquals(failed("The club is reading Dune now. Try again."), reads.choose(SpaceBook("new", "New"), now = true, over = "cb-salt"))
        assertEquals("nor when it named none", failed("The club is reading Dune now. Try again."), reads.start(emma, over = null, day = null))
        assertTrue((asked("startClubBook") + asked("chooseClubBook")).isEmpty())
        assertEquals("and the page shows what it reads", "Dune", reads.now)
        assertEquals("asked again it goes", Outcome.Saved, reads.start(emma, over = "cb-dune", day = null))
    }

    @Test fun `nothing is replaced while the club can't be asked what it reads`() = opened { reads ->
        for ((error, words) in listOf(broken to "Couldn't start that book. Try again.", lost to BookActions.OFFLINE)) {
            fails("club ", error)
            assertEquals(failed(words), reads.start(emma, over = "cb-salt", day = null))
        }
        fails("club ", broken)
        assertEquals(failed("Couldn't save that book. Try again."), reads.choose(SpaceBook("new", "New"), now = true, over = "cb-salt"))
        assertTrue((asked("startClubBook") + asked("chooseClubBook")).isEmpty())
    }

    @Test fun `with the other one finished since it just starts`() = opened { reads ->
        service.tide { it.copy(books = listOf(emma)) }
        assertEquals(Outcome.Saved, reads.start(emma, over = "cb-salt", day = null))
        assertEquals("Emma", reads.now)
    }

    @Test fun `one that somebody started, or took off, since says so`() = opened { reads ->
        service.tide { it.copy(books = listOf(emma.copy(current = true))) }
        assertEquals(failed("The club is reading Emma already."), reads.start(emma, over = "cb-salt", day = "2027-01-28"))
        assertEquals(failed("That book isn't in the club anymore."), reads.start(dune, over = "cb-emma", day = null))
        assertTrue(asked("startClubBook").isEmpty())
        fails("finishClubBook", notYours)
        assertEquals(failed("That book isn't in the club anymore."), reads.finish(dune))
        fails("dropClubBook", notYours)
        assertEquals("it isn't taken off while it's read", failed("The club is reading Emma already."), reads.drop(emma))
        fails("setClubFinishDay", notYours)
        assertEquals(failed("That book isn't in the club anymore."), reads.setDay(dune, "2027-01-28"))
    }

    @Test fun `a lost answer isn't a failure when it was done`() = opened { reads ->
        loses("startClubBook")
        assertEquals(Outcome.Saved, reads.start(emma, over = "cb-salt", day = null))
        loses("setClubFinishDay")
        assertEquals(Outcome.Saved, reads.setDay(emma, "2027-01-28"))
        loses("finishClubBook")
        assertEquals(Outcome.Saved, reads.finish(emma))
        loses("dropClubBook")
        assertEquals(Outcome.Saved, reads.drop(dune))
        loses("chooseClubBook")
        assertEquals(Outcome.Saved, reads.choose(SpaceBook("new", "New"), now = true, over = null))
        assertEquals(Outcome.Saved, reads.choose(SpaceBook("newer", "Newer"), now = false, over = null))
        assertEquals("new" to listOf("newer"), reads.now to reads.next)
        assertEquals("each was sent once", 6, service.asked.count { "ClubBook" in it || "FinishDay" in it })
    }

    @Test fun `what failed says so, in its own words`() = opened { reads ->
        for ((error, offline) in listOf(broken to false, lost to true)) {
            fun words(own: String) = failed(if (offline) BookActions.OFFLINE else own)
            fails("startClubBook", error)
            assertEquals(words("Couldn't start that book. Try again."), reads.start(emma, over = "cb-salt", day = null))
            fails("finishClubBook", error)
            assertEquals(words("Couldn't mark it finished. Try again."), reads.finish(reads.club.current!!))
            fails("dropClubBook", error)
            assertEquals(words("Couldn't remove that book. Try again."), reads.drop(emma))
            fails("chooseClubBook", error)
            assertEquals(words("Couldn't save that book. Try again."), reads.choose(SpaceBook("new", "New"), now = false, over = null))
            fails("setClubFinishDay", error)
            assertEquals(words("Couldn't save the date. Try again."), reads.setDay(emma, "2027-01-28"))
            assertEquals(words("Couldn't remove the date. Try again."), reads.setDay(dune, null))
        }
        assertEquals("The Salt Road" to listOf("Emma", "Dune"), reads.now to reads.next)
    }

    @Test fun `who doesn't run the club anymore is told, and the page knows`() = opened { reads ->
        youAre(ClubRole.Member)
        val books = failed("Only club admins can set the club's books.")
        assertEquals(books, reads.start(emma, over = "cb-salt", day = null))
        assertEquals(books, reads.choose(SpaceBook("new", "New"), now = true, over = "cb-salt"))
        assertEquals(books, reads.choose(SpaceBook("new", "New"), now = false, over = null))
        assertEquals(books, reads.drop(emma))
        assertEquals(books, reads.finish(reads.club.current!!))
        assertEquals(failed("Only the owner and admins can change the date."), reads.setDay(emma, "2027-01-28"))
        assertEquals(ClubRole.Member, reads.club.role)
    }

    @Test fun `out of the club meanwhile, its pages close, which says enough`() = opened { reads ->
        val told = mutableListOf<String>()
        main.launch { store.gone.collect { told += it.words } }
        service.clubs = service.clubs.filter { it.id != "tide" }
        service.clubPages = emptyMap()
        assertEquals(Outcome.Busy, reads.start(emma, over = "cb-salt", day = null))
        assertEquals(listOf("You're not in Tidewater anymore."), told)
    }

    @Test fun `two taps are one, and one change at a time`() = opened { reads ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("startClubBook")) gate.await() }
        var first: Outcome? = null
        main.launch { first = reads.start(emma, over = "cb-salt", day = null) }
        assertEquals("cb-emma", reads.busy.value)
        assertEquals(Outcome.Busy, reads.start(emma, over = "cb-salt", day = null))
        assertEquals(Outcome.Busy, reads.start(dune, over = "cb-salt", day = null))
        gate.complete(Unit)
        assertEquals(Outcome.Saved, first)
        assertNull(reads.busy.value)
        assertEquals(listOf("startClubBook cb-emma null"), asked("startClubBook"))
    }

    @Test fun `a new one is chosen for now or next`() = opened { reads ->
        assertEquals(Outcome.Saved, reads.choose(SpaceBook("new", "New"), now = false, over = null))
        assertEquals("The Salt Road" to listOf("new", "Emma", "Dune"), reads.now to reads.next)
        assertEquals(Outcome.Saved, reads.choose(SpaceBook("newer", "Newer"), now = true, over = "cb-salt"))
        assertEquals("newer" to "The Salt Road", reads.now to reads.done.first())
        assertEquals(listOf("chooseClubBook tide new next", "chooseClubBook tide newer now"), asked("chooseClubBook"))
    }

    @Test fun `one the club has already starts in one step, with its day if that's still ahead`() = opened { reads ->
        assertEquals(Outcome.Saved, reads.choose(dune.book, now = true, over = "cb-salt"))
        assertEquals("its day passed long ago", listOf("startClubBook cb-dune null"), asked("startClubBook"))
        service.tide { it.copy(books = it.books.map { book -> if (book.id == "cb-emma") book.copy(finishBy = "2026-12-31") else book }) }
        assertEquals(Outcome.Saved, reads.choose(emma.book, now = true, over = "cb-dune"))
        assertEquals("today still counts", "startClubBook cb-emma 2026-12-31", asked("startClubBook").last())
        assertEquals("one it has read is read again", Outcome.Saved, reads.choose(SpaceBook("b-Persuasion", "Persuasion"), now = true, over = "cb-emma"))
        assertEquals("Persuasion", reads.now)
        assertEquals(false, "Persuasion" in reads.done)
    }

    @Test fun `what it reads now stays when it's picked again`() = opened { reads ->
        val since = reads.club.current
        assertEquals(Outcome.Saved, reads.choose(ROAD, now = true, over = "cb-salt"))
        assertEquals(Outcome.Saved, reads.choose(ROAD, now = false, over = null))
        assertEquals(since, reads.club.current)
        assertTrue("nothing is sent for it", (asked("startClubBook") + asked("chooseClubBook")).isEmpty())
    }

    @Test fun `a finished one waits again`() = opened { reads ->
        assertEquals(Outcome.Saved, reads.choose(SpaceBook("b-Persuasion", "Persuasion"), now = false, over = null))
        assertEquals(true to false, ("Persuasion" in reads.next) to ("Persuasion" in reads.done))
    }

    @Test fun `half of a new book's two steps leaves the page with what's true`() = opened { reads ->
        // The one before is finished, and then the connection goes.
        service.before = {
            if (it.startsWith("chooseClubBook")) {
                service.tide { club -> club.copy(books = club.upNext, finished = listOf(club.current!!.copy(current = false)) + club.finished) }
                throw slow
            }
        }
        assertEquals(failed("Couldn't save that book. Try again."), reads.choose(SpaceBook("new", "New"), now = true, over = "cb-salt"))
        assertNull(reads.now)
        service.before = {}
        assertEquals("the same tap again puts it right", Outcome.Saved, reads.choose(SpaceBook("new", "New"), now = true, over = "cb-salt"))
        assertEquals("new", reads.now)
    }

    @Test fun `finishing, taking off and the day`() = opened { reads ->
        assertEquals(Outcome.Saved, reads.setDay(reads.club.current!!, "2027-01-28"))
        assertEquals("2027-01-28", reads.club.current?.finishBy)
        assertEquals(Outcome.Saved, reads.setDay(reads.club.current!!, null))
        assertNull(reads.club.current?.finishBy)
        assertEquals(Outcome.Saved, reads.drop(emma))
        assertEquals(Outcome.Saved, reads.finish(reads.club.current!!))
        assertEquals(null to listOf("Dune"), reads.now to reads.next)
        assertEquals("The Salt Road", reads.done.first())
    }
}
