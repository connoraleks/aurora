package live.bookworms.app.clubs

import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.LATELY
import live.bookworms.app.data.ME
import live.bookworms.app.data.Poll
import live.bookworms.app.data.PollOption
import live.bookworms.app.data.PollVote
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What a club asks itself: that a vote counts once and as it was last tapped, and that a poll is started once. */
class PollsModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withPolls()
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private val club by lazy { main.kept(ClubModel(service, clubs, copies, ME, "tide") { ZoneOffset.UTC }) }
    private fun model() = main.kept(PollsModel(service, club, friends, "tide", ME, notes) { NOON })
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val no = BackendError(403, ClubCareBackend.NOT_YOURS, "no")

    private fun opened(work: suspend (PollsModel) -> Unit) = runBlocking {
        clubs.load()
        val model = model().apply { load() }
        service.asked.clear()
        work(model)
    }

    private fun PollsModel.find(id: String) = page.value.polls?.find { it.id == id }
    private fun PollsModel.mine(id: String) = find(id)!!.picksOf(ME)
    private fun Poll?.counts() = this!!.options.map { count(it.id) }
    private fun said(id: String) = service.polls.getValue("tide").find { it.id == id }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun failed(words: String) = Outcome.Failed(words)
    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw slow } }
    private fun change(id: String, change: (Poll) -> Poll?) { service.polls += "tide" to service.polls.getValue("tide").mapNotNull { if (it.id == id) change(it) else it } }
    private fun role(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role) }
    }

    @Test fun `the latest is first`() = opened { model ->
        assertEquals(listOf("p-when", "p-cake", "p-old"), model.page.value.polls?.map { it.id })
        assertNull(model.page.value.old)
    }

    @Test fun `what can't be asked stays as it was`() = opened { model ->
        fails("polls", lost)
        model.load()
        assertEquals(3 to Old.Offline, model.page.value.polls?.size to model.page.value.old)
        val fresh = model().apply { load() }
        assertEquals(null to Old.Offline, fresh.page.value.polls to fresh.page.value.old)
        service.before = {}
        fresh.load()
        assertEquals(3 to null, fresh.page.value.polls?.size to fresh.page.value.old)
    }

    @Test fun `where you pick one, another takes its place and the same takes it back`() = opened { model ->
        model.vote("p-cake", "p-cake-0")
        assertEquals(setOf("p-cake-0") to listOf(1, 1), model.mine("p-cake") to model.find("p-cake").counts())
        model.vote("p-cake", "p-cake-1")
        assertEquals(setOf("p-cake-1") to listOf(0, 2), model.mine("p-cake") to model.find("p-cake").counts())
        assertEquals(2, model.find("p-cake")?.voters)
        model.vote("p-cake", "p-cake-1")
        assertEquals(emptySet<String>() to listOf(0, 1), model.mine("p-cake") to model.find("p-cake").counts())
        assertEquals(listOf("pickOne p-cake p-cake-0", "pickOne p-cake p-cake-1", "pickOne p-cake null"), asked("pick"))
        assertEquals(said("p-cake"), model.find("p-cake"))
    }

    @Test fun `where you pick any, each is by itself`() = opened { model ->
        model.vote("p-when", "p-when-0")
        model.vote("p-when", "p-when-2")
        assertEquals(listOf(3, 1, 1) to 3, model.find("p-when").counts() to model.find("p-when")?.voters)
        model.vote("p-when", "p-when-0")
        assertEquals(setOf("p-when-2") to listOf(2, 1, 1), model.mine("p-when") to model.find("p-when").counts())
        assertEquals(listOf("pickAny p-when-0 true", "pickAny p-when-2 true", "pickAny p-when-0 false"), asked("pick"))
    }

    @Test fun `it shows at once, and of several fast ones the last is saved`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("pick")) held.await() }
        model.vote("p-cake", "p-cake-0")
        assertEquals(setOf("p-cake-0"), model.mine("p-cake"))
        model.vote("p-cake", "p-cake-1")
        model.vote("p-cake", "p-cake-0")
        assertEquals(setOf("p-cake-0") to listOf(1, 1), model.mine("p-cake") to model.find("p-cake").counts())
        model.vote("p-when", "p-when-0")
        model.vote("p-when", "p-when-0")
        assertEquals(emptySet<String>(), model.mine("p-when"))
        held.complete(Unit)
        assertEquals(setOf("p-cake-0") to emptySet<String>(), said("p-cake")?.picksOf(ME) to said("p-when")?.picksOf(ME))
        assertEquals(setOf("p-cake-0") to emptySet<String>(), model.mine("p-cake") to model.mine("p-when"))
        assertNull(notes.now.value)
    }

    @Test fun `polls asked for before a vote don't undo it, and those from after it decide`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.after = { if (it.startsWith("polls")) held.await() }
        main.launch { model.load() }
        model.vote("p-cake", "p-cake-0")
        held.complete(Unit)
        assertEquals(setOf("p-cake-0"), model.mine("p-cake"))
        service.after = {}
        change("p-cake") { it.copy(votes = listOf(PollVote("p-cake-1", ME))) }
        model.load()
        assertEquals("you changed it on another phone", setOf("p-cake-1"), model.mine("p-cake"))
    }

    @Test fun `a vote that isn't saved goes back`() = opened { model ->
        fails("pick", broken)
        model.vote("p-cake", "p-cake-0")
        assertEquals(listOf(0, 1), model.find("p-cake").counts())
        assertEquals("Couldn't save your vote. Try again.", notes.now.value?.text)
        fails("pick", lost)
        model.vote("p-when", "p-when-0")
        assertEquals(listOf(2, 1, 0), model.find("p-when").counts())
        assertEquals(BookActions.OFFLINE, notes.now.value?.text)
    }

    @Test fun `in one closed meanwhile it goes back, and that's said`() = opened { model ->
        change("p-cake") { it.copy(closedAt = LATELY) }
        model.vote("p-cake", "p-cake-0")
        assertEquals(listOf(0, 1), model.find("p-cake").counts())
        assertFalse(model.find("p-cake")!!.isOpen(NOON))
        assertEquals("This poll is closed.", notes.now.value?.text)
        service.asked.clear()
        model.vote("p-cake", "p-cake-0")
        assertEquals("a closed one takes none", emptyList<String>(), asked("pick"))
    }

    @Test fun `in one deleted meanwhile it goes with it`() = opened { model ->
        change("p-cake") { null }
        model.vote("p-cake", "p-cake-0")
        assertNull(model.find("p-cake"))
        assertEquals("That poll was deleted.", notes.now.value?.text)
        change("p-when") { null }
        model.vote("p-when", "p-when-0")
        assertNull(model.find("p-when"))
    }

    @Test fun `a vote already taken back on another phone is taken back`() = opened { model ->
        model.vote("p-cake", "p-cake-0")
        change("p-cake") { it.copy(votes = it.votes.filter { vote -> vote.userId != ME }) }
        model.vote("p-cake", "p-cake-0")
        assertEquals(emptySet<String>(), model.mine("p-cake"))
        assertNull(notes.now.value)
        model.vote("p-when", "p-when-1")
        change("p-when") { it.copy(votes = it.votes.filter { vote -> vote.userId != ME }) }
        model.vote("p-when", "p-when-1")
        assertEquals(emptySet<String>(), model.mine("p-when"))
        assertNull(notes.now.value)
    }

    @Test fun `out of the club there's nothing left, and no word about a vote`() = opened { model ->
        service.clubs = emptyList()
        service.clubPages = emptyMap()
        model.vote("p-cake", "p-cake-0")
        assertNull(model.page.value.polls)
        assertNull(notes.now.value)
        assertTrue(club.page.value.gone)
    }

    @Test fun `whoever you block isn't in it from that moment on`() = opened { model ->
        friends.load()
        service.blockedIds += "leo"
        friends.load(force = true)
        assertEquals(listOf("p-when", "p-cake"), model.page.value.polls?.map { it.id })
        assertEquals(listOf(1, 0, 0), model.find("p-when").counts())
    }

    // Starting one

    private val asks = listOf("Yes", "No")

    @Test fun `one that's started is the first, without its blank answers`() = opened { model ->
        assertEquals(Outcome.Saved, model.create("f", "  Snacks? ", listOf(" Yes", "", "No ", "  "), many = true))
        val made = model.page.value.polls!!.first()
        assertEquals(Triple("Snacks?", listOf("Yes", "No"), true), Triple(made.question, made.options.map { it.label }, made.many))
        assertEquals(1, asked("createPoll").size)
    }

    @Test fun `one that failed isn't there, and a second tap waits for the first`() = opened { model ->
        fails("createPoll", broken)
        assertEquals(failed("Couldn't create the poll. Try again."), model.create("f", "Snacks?", asks, false))
        fails("createPoll", lost)
        assertEquals(failed(BookActions.OFFLINE), model.create("f", "Snacks?", asks, false))
        fails("createPoll", no)
        assertEquals(failed("Only members can start a poll."), model.create("f", "Snacks?", asks, false))
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("createPoll")) held.await() }
        main.launch { model.create("f", "Snacks?", asks, false) }
        assertEquals(Outcome.Busy, model.create("f", "Snacks?", asks, false))
        held.complete(Unit)
        assertEquals(1, service.polls.getValue("tide").count { it.question == "Snacks?" })
    }

    @Test fun `when the answer got lost it looks first`() = opened { model ->
        loses("createPoll")
        assertEquals(Outcome.Saved, model.create("f", "Snacks?", asks, false))
        assertEquals("Snacks?", model.page.value.polls?.first()?.question)
        assertEquals(1, asked("createPoll").size)
    }

    @Test fun `when nobody can say, the next try from that form finds it`() = opened { model ->
        service.after = { if (it.startsWith("createPoll")) { service.before = { q -> if (q.startsWith("polls")) throw slow }; throw slow } }
        assertEquals(failed("Couldn't create the poll. Try again."), model.create("f", "Snacks?", asks, false))
        assertEquals("still nobody can say", failed(BookActions.OFFLINE), model.create("f", "Snacks?", asks, false))
        service.before = {}
        assertEquals(Outcome.Saved, model.create("f", "Snacks?", asks, false))
        assertEquals(1, asked("createPoll").size)
        service.after = {}
        assertEquals("another with the same words is another", Outcome.Saved, model.create("g", "Snacks?", asks, false))
        assertEquals(2, asked("createPoll").size)
    }

    @Test fun `nor does the same question from another form make a second`() = opened { model ->
        service.after = { if (it.startsWith("createPoll")) { service.before = { q -> if (q.startsWith("polls")) throw slow }; throw slow } }
        model.create("f", "Snacks?", asks, false)
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, model.create("g", "Snacks?", asks, false))
        assertEquals(1, asked("createPoll").size)
    }

    @Test fun `while nobody knows which are there, none is started`() = runBlocking {
        clubs.load()
        val model = model()
        change("p-cake") { it.copy(question = "Snacks?", options = listOf(PollOption("a", "Yes"), PollOption("b", "No"))) }
        fails("polls", lost)
        assertEquals(failed(BookActions.OFFLINE), model.create("f", "Snacks?", asks, false))
        assertEquals(emptyList<String>(), asked("createPoll"))
        service.before = { if (it.startsWith("createPoll")) throw slow }
        assertEquals("an older one isn't it", failed("Couldn't create the poll. Try again."), model.create("f", "Snacks?", asks, false))
    }

    @Test fun `changed after that, the first stays, and only who says so again asks both`() = opened { model ->
        service.after = { if (it.startsWith("createPoll")) { service.before = { q -> if (q.startsWith("polls")) throw slow }; throw slow } }
        model.create("f", "Snaks?", asks, false)
        service.before = {}
        service.after = {}
        fun there() = service.polls.getValue("tide").map { it.question }.filter { it.startsWith("Sna") }
        assertEquals(failed("Your first version was created after all. To ask this one too, tap Create again."), model.create("f", "Snacks?", asks, false))
        assertEquals("the club was told of it", listOf("Snaks?"), there())
        assertEquals(emptyList<String>(), asked("deletePoll"))
        assertEquals(Outcome.Saved, model.create("f", "Snacks?", asks, false))
        assertEquals(listOf("Snacks?", "Snaks?"), there())
    }

    // Closing and deleting

    @Test fun `a closed one stays, and a deleted one doesn't`() = opened { model ->
        assertEquals(Outcome.Saved, model.close("p-when"))
        assertFalse(model.find("p-when")!!.isOpen(NOON))
        assertEquals(Outcome.Saved, model.delete("p-when"))
        assertNull(model.find("p-when"))
        fails("polls", lost)
        assertEquals(Outcome.Saved, model.close("p-cake"))
        assertFalse("also when nothing can be asked after it", model.find("p-cake")!!.isOpen(NOON))
        assertEquals(Outcome.Saved, model.delete("p-cake"))
        assertNull(model.find("p-cake"))
    }

    @Test fun `closing one leaves your vote in another`() = opened { model ->
        fails("polls", lost)
        model.vote("p-cake", "p-cake-0")
        model.vote("p-when", "p-when-0")
        model.close("p-when")
        assertEquals(setOf("p-cake-0") to setOf("p-when-0"), model.mine("p-cake") to model.mine("p-when"))
    }

    @Test fun `what fails is as it was`() = opened { model ->
        fails("closePoll", broken)
        assertEquals(failed("Couldn't close the poll. Try again."), model.close("p-when"))
        assertTrue(model.find("p-when")!!.isOpen(NOON))
        fails("deletePoll", lost)
        assertEquals(failed(BookActions.OFFLINE), model.delete("p-when"))
        assertEquals("When should we meet in February?", model.find("p-when")?.question)
    }

    @Test fun `a lost answer is looked up`() = opened { model ->
        loses("closePoll")
        assertEquals(Outcome.Saved, model.close("p-when"))
        loses("deletePoll")
        assertEquals(Outcome.Saved, model.delete("p-when"))
    }

    @Test fun `who doesn't run the club anymore is told, and one that's gone is gone`() = opened { model ->
        role(ClubRole.Member)
        assertEquals(failed("Only who started it and the club's admins can do that."), model.close("p-when"))
        assertEquals(failed("Only who started it and the club's admins can do that."), model.delete("p-when"))
        assertEquals("your own", Outcome.Saved, model.close("p-cake"))
        change("p-cake") { null }
        assertEquals("gone is what you wanted", Outcome.Saved, model.delete("p-cake"))
        change("p-when") { null }
        assertEquals(failed("That poll was deleted."), model.close("p-when"))
        assertNull(model.find("p-when"))
    }
}
