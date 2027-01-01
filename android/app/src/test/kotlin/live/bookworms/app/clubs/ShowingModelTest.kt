package live.bookworms.app.clubs

import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubShare
import live.bookworms.rules.ClubStage
import live.bookworms.rules.Moment
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What a club shows who isn't in it, whether you may share that, and the link. */
class ShowingModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withClubs().withShowing()
    private val copies by lazy { copiesIn(folder.root) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, Notes()) { service.itIs }) }
    private val club by lazy { main.kept(ClubModel(service, clubs, copies, ME, "tide") { ZoneOffset.UTC }) }
    private val model by lazy { main.kept(ShowingModel(service, club, "tide")) }
    private val offline = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val refused = BackendError(403, "42501", "club_share_not_allowed")

    private fun opened(work: suspend () -> Unit) = runBlocking {
        clubs.load()
        club.load()
        model.load()
        service.asked.clear()
        work()
    }

    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private val shares get() = model.showing.value?.shares(onVote = true) == true

    @Test fun `who runs it may share what's up for vote`() = opened {
        assertTrue(shares)
        assertEquals(ClubStage.Voting, model.showing.value?.stage)
        assertFalse("what's up next has it only without a vote", model.showing.value!!.shares(onVote = false))
    }

    @Test fun `what was known stays when it can't be asked again`() = opened {
        fails("clubShowing", offline)
        model.load()
        assertTrue(shares)
    }

    @Test fun `nothing shows while it couldn't be asked at all`() = runBlocking {
        fails("clubShowing", broken)
        clubs.load()
        model.load()
        assertNull(model.showing.value)
    }

    @Test fun `it goes with the club`() = opened {
        service.clubs = emptyList()
        club.load()
        assertNull(model.showing.value)
    }

    @Test fun `an answer that comes late doesn't undo a newer one`() = opened {
        val late = CompletableDeferred<Unit>()
        var first = true
        service.after = {
            if (it.startsWith("clubShowing") && first) {
                first = false
                late.await()
            }
        }
        main.launch { model.load() }
        service.withShowing(ClubStage.UpNext)
        model.load()
        late.complete(Unit)
        assertEquals(ClubStage.UpNext, model.showing.value?.stage)
    }

    @Test fun `it's asked again when the page says something else than it does`() = opened {
        model.agrees(onVote = true, books = true)
        assertEquals("it says the same", emptyList<String>(), asked("clubShowing"))
        service.withShowing(books = emptyList())
        model.agrees(onVote = true, books = false)
        assertFalse(shares)
        service.withShowing(ClubStage.UpNext)
        model.agrees(onVote = false, books = true)
        assertEquals("a vote that's open has it, whatever is up next", 1, asked("clubShowing").size)
    }

    @Test fun `the link comes with its picture`() = opened {
        assertEquals(Handed.Picture(Moment.ClubShowing("tide", "Tidewater", false, SHARED)), model.share("Tidewater", upNext = false))
        assertEquals(listOf("shareClubLink tide"), service.asked)
    }

    @Test fun `once it's for who runs the club alone, it says so and Share goes`() = opened {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = ClubRole.Member) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = ClubRole.Member) }
        assertEquals(Handed.Failed(ClubShare.NOT_ALLOWED), model.share("Tidewater", upNext = false))
        assertFalse(shares)
    }

    @Test fun `out of the club there's nothing more to say`() = opened {
        service.clubs = emptyList()
        fails("shareClubLink", refused)
        assertEquals(Handed.Nothing, model.share("Tidewater", upNext = false))
    }

    @Test fun `what went wrong is said`() = opened {
        fails("shareClubLink", offline)
        assertEquals(Handed.Failed(BookActions.OFFLINE), model.share("Tidewater", upNext = true))
        for (error in listOf(broken, BackendError(504, "timeout", ""))) {
            fails("shareClubLink", error)
            assertEquals(Handed.Failed(ClubShare.PROBLEM), model.share("Tidewater", upNext = true))
        }
        assertTrue(shares)
    }
}
