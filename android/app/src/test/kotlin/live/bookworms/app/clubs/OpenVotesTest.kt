package live.bookworms.app.clubs

import java.io.File
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.Adding
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.ShelfModel
import live.bookworms.rules.FoundBook
import live.bookworms.rules.Suggestion
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** A book you come across, for a club that's picking one. */
class OpenVotesTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withVote(VoteStatus.Nominating)
    private val notes = Notes()
    private val shelf by lazy { main.kept(ShelfModel(service, copiesIn(File(folder.root, "copies")), ME) { 0L }) }
    private val votes by lazy { main.kept(OpenVotes(service, main.kept(Adding(service, shelf, main.kept(BookActions(service, shelf, notes)))), ME, notes)) }
    private val orlando = Suggestion("k", "b-orlando", FoundBook("Orlando", authors = listOf("Virginia Woolf"), bookId = "b-orlando"), "")
    private val lost = BackendError(504, "timeout", "")

    private fun suggested() = service.asked.filter { it.startsWith("nominate") }

    @Test fun `each club that takes nominations`() = runBlocking {
        votes.load()
        assertEquals(listOf("r-feb" to "Tidewater"), votes.rounds.value.map { it.id to it.club })
        // What couldn't be asked stays as it was.
        service.before = { throw lost }
        votes.load()
        assertEquals(1, votes.rounds.value.size)
        service.before = {}
        service.withVote(VoteStatus.Voting)
        votes.load()
        assertEquals(0, votes.rounds.value.size)
    }

    @Test fun `it's there once the database says so, also when its answer got lost`() = runBlocking {
        votes.load()
        val round = votes.rounds.value.single()
        service.after = { if (it.startsWith("nominate")) throw lost }
        assertEquals(Outcome.Saved, votes.suggest(orlando, round, "Found in Discover"))
        assertEquals("Suggested Orlando to Tidewater.", notes.now.value?.text)
        assertEquals(listOf("nominate r-feb b-orlando Found in Discover"), suggested())
    }

    @Test fun `what went wrong is said as it is`() = runBlocking {
        votes.load()
        val round = votes.rounds.value.single()
        service.before = { if (it.startsWith("nominate")) throw BackendError(500, "XX000", "no") }
        assertEquals(Outcome.Failed("Couldn't nominate that book. Try again."), votes.suggest(orlando, round, ""))
        service.before = { throw BackendError(null, "offline", "") }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), votes.suggest(orlando, round, ""))
        service.before = {}
        service.votes = service.votes.mapValues { (_, all) -> all.map { it.copy(round = it.round.copy(each = 1)) } }
        assertEquals(Outcome.Failed("You've used all your nominations for this round."), votes.suggest(orlando, round, ""))
        service.votes = emptyMap()
        assertEquals(Outcome.Failed("That round was canceled."), votes.suggest(orlando, round, ""))
        assertEquals("and it isn't offered anymore", 0, votes.rounds.value.size)
        assertNull(notes.now.value)
    }

    @Test fun `a second tap does nothing`() = runBlocking {
        votes.load()
        val round = votes.rounds.value.single()
        var again: Outcome? = null
        service.before = { if (it.startsWith("nominate") && again == null) { again = Outcome.Saved; again = votes.suggest(orlando, round, "") } }
        votes.suggest(orlando, round, "")
        assertEquals(Outcome.Busy, again)
        assertEquals(1, suggested().size)
    }
}
