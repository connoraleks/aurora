package live.bookworms.app.clubs

import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.BroughtList
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.RoundDetail
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.BookVote
import live.bookworms.rules.ClubRole
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** A vote on the next book: each step is taken once, and your order isn't lost and isn't sent by itself. */
class VoteModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend()
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private val clubs by lazy { main.kept(ClubStore(service, copies, ME, notes) { NOON }) }
    private val club by lazy { main.kept(ClubModel(service, clubs, copies, ME, "tide") { ZoneOffset.UTC }) }
    private fun model(me: String = ME) = main.kept(VoteModel(service, club, friends, copies, "tide", me, notes))
    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val no = BackendError(403, ClubCareBackend.NOT_YOURS, "no")

    private fun opened(status: VoteStatus = VoteStatus.Nominating, ballot: List<String> = emptyList(), role: ClubRole = ClubRole.Owner, work: suspend (VoteModel) -> Unit) = runBlocking {
        service.withVote(status, ballot)
        role(role)
        clubs.load()
        val model = model().apply { load() }
        service.asked.clear()
        work(model)
    }

    private fun role(role: ClubRole) {
        service.clubs = service.clubs.map { if (it.id == "tide") it.copy(role = role) else it }
        service.clubPages = service.clubPages.mapValues { (_, club) -> club.copy(role = role) }
    }

    private val VoteModel.now get() = page.value
    private val VoteModel.open get() = page.value.open
    private fun VoteModel.names() = open?.nominations?.map { it.book.title }
    private fun there() = service.votes.getValue("tide").find { it.round.status != VoteStatus.Closed }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun failed(words: String) = Outcome.Failed(words)
    private fun fails(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw slow } }

    /** The answer of [part] is lost, and after it nothing about the rounds can be asked. */
    private fun cuts(part: String) { service.after = { if (it.startsWith(part)) { service.before = { q -> if (q.startsWith("round")) throw slow }; throw slow } } }
    private fun restored() { service.before = {}; service.after = {} }
    private fun change(change: (RoundDetail) -> RoundDetail?) { service.votes += "tide" to service.votes.getValue("tide").mapNotNull { if (it.round.status != VoteStatus.Closed) change(it) else it } }
    private fun RoundDetail.at(status: VoteStatus) = copy(round = round.copy(status = status))

    // What's there

    @Test fun `the open round and the one before it`() = opened { model ->
        assertEquals("February pick" to "November pick", model.open?.round?.title to model.now.last?.round?.title)
        assertEquals(listOf("Hild", "Matrix", "Circe"), model.names())
        assertEquals(listOf("Dune", "Orlando"), model.now.wishes.map { it.book.title })
        assertTrue(model.now.known)
    }

    @Test fun `when none is open there's only the last one, and what to vote on`() = opened(VoteStatus.Closed) { model ->
        assertNull(model.open)
        assertEquals("February pick", model.now.last?.round?.title)
        assertEquals(2, model.now.wishes.size)
    }

    @Test fun `while you vote nobody asks for more books`() = opened(VoteStatus.Voting) { model ->
        model.load()
        assertEquals(emptyList<String>() to 0, asked("voteBooks") to model.now.wishes.size)
    }

    @Test fun `what can't be asked stays as it was, and is unknown the first time`() = opened { model ->
        fails("rounds", lost)
        model.load()
        assertEquals("February pick" to Old.Offline, model.open?.round?.title to model.now.old)
        val fresh = model().apply { load() }
        assertEquals(false to Old.Offline, fresh.now.known to fresh.now.old)
        restored()
        fails("voteBooks", broken)
        fresh.load()
        assertEquals("the round is there without them", true to null, fresh.now.known to fresh.now.old)
    }

    @Test fun `a book of somebody you blocked stays, without who and why`() = opened { model ->
        friends.load()
        service.blockedIds += "ana"
        friends.load(force = true)
        val (hild, matrix, circe) = model.open!!.nominations
        assertEquals(null to null, hild.by to hild.pitch)
        assertEquals("the wishlists' stay theirs", "On 2 wishlists", matrix.pitch)
        assertEquals(ME, circe.by?.id)
        assertEquals(listOf(listOf("leo"), listOf(ME)), model.now.wishes.map { it.wantedBy })
        service.blockedIds += "leo"
        friends.load(force = true)
        assertEquals("only what somebody here wants", listOf("Orlando"), model.now.wishes.map { it.book.title })
    }

    @Test fun `one by somebody the database doesn't name says no more about them`() = opened { model ->
        change { its -> its.copy(nominations = its.nominations.map { if (it.id == "n-hild") it.copy(by = null) else it }) }
        model.load()
        assertNull(model.open!!.nominations.first().pitch)
        change { its -> its.copy(nominations = its.nominations.map { if (it.id == "n-hild") it.copy(byId = null) else it }) }
        model.load()
        assertEquals("their account is gone, the words are the club's", "Long, but we have all winter", model.open!!.nominations.first().pitch)
    }

    @Test fun `out of the club there's nothing left`() = opened(VoteStatus.Voting) { model ->
        model.arrange(listOf("n-circe"))
        service.clubs = emptyList()
        service.clubPages = emptyMap()
        model.load()
        assertEquals(KnownVote(), model.now)
    }

    @Test fun `who's in it, and who of them brought a list`() = opened { model ->
        service.withWishes(BroughtList(ME))
        model.load()
        assertEquals(listOf(ME, "ana", "leo", "left"), model.now.here.map { it.userId })
        assertEquals("not who left", listOf("ana", "leo", ME), model.now.lists.map { it.userId })
        friends.load()
        service.blockedIds += "ana"
        friends.load(force = true)
        assertEquals(listOf(ME, "leo", "left") to listOf("leo", ME), model.now.here.map { it.userId } to model.now.lists.map { it.userId })
    }

    // Starting one

    @Test fun `a round starts once, with the books you picked`() = opened(VoteStatus.Closed) { model ->
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("startRound")) held.await() }
        main.launch { model.start("  Spring  ", 3, listOf(DUNE.id)) }
        assertEquals(Outcome.Busy, model.start("Spring", 3, listOf(DUNE.id)))
        held.complete(Unit)
        assertEquals(listOf("startRound tide 'Spring' 3 [b-dune]"), asked("startRound"))
        assertEquals("Spring" to listOf("Dune"), model.open?.round?.title to model.names())
    }

    @Test fun `why it didn't start`() = opened(VoteStatus.Closed) { model ->
        fails("startRound", broken)
        assertEquals(failed("Couldn't start the round. Try again."), model.start("", 2, emptyList()))
        fails("startRound", lost)
        assertEquals(failed(BookActions.OFFLINE), model.start("", 2, emptyList()))
        fails("startRound", no)
        assertEquals(failed("Only club admins can start a round."), model.start("", 2, emptyList()))
        restored()
        // Another admin was first.
        service.startRound("tide", "Theirs", 2, emptyList())
        assertEquals(failed("Finish the open round first."), model.start("", 2, emptyList()))
        assertEquals("and there it is", "Theirs", model.open?.round?.title)
    }

    @Test fun `one that started without an answer is there`() = opened(VoteStatus.Closed) { model ->
        loses("startRound")
        assertEquals(Outcome.Saved, model.start("Spring", 2, emptyList()))
        assertEquals("Spring", model.open?.round?.title)
    }

    @Test fun `also when it's found only at the next try`() = opened(VoteStatus.Closed) { model ->
        cuts("startRound")
        assertEquals(failed("Couldn't start the round. Try again."), model.start("Spring", 2, emptyList()))
        restored()
        assertEquals(Outcome.Saved, model.start("Spring", 2, emptyList()))
        assertEquals("Spring", model.open?.round?.title)
    }

    // Nominating

    @Test fun `a book goes in with why, and out again`() = opened { model ->
        assertEquals(Outcome.Saved, model.nominate("r-feb", DUNE.id, "  Worms!  "))
        assertEquals(listOf("nominate r-feb b-dune Worms!"), asked("nominate"))
        val dune = model.open!!.nominations.last()
        assertEquals("Dune" to "Worms!", dune.book.title to dune.pitch)
        assertFalse("it's not on the list anymore", model.now.wishes.any { it.book == DUNE })
        assertEquals(Outcome.Saved, model.withdraw(dune.id))
        assertEquals(listOf("Hild", "Matrix", "Circe"), model.names())
        model.nominate("r-feb", DUNE.id, "  ")
        assertEquals("nominate r-feb b-dune null", asked("nominate").last())
    }

    @Test fun `why a book didn't go in`() = opened { model ->
        assertEquals(failed("That book is already nominated."), model.nominate("r-feb", HILD.id, null))
        assertEquals("yours from before as well", failed("That book is already nominated."), model.nominate("r-feb", CIRCE.id, null))
        fails("nominate", lost)
        assertEquals(failed(BookActions.OFFLINE), model.nominate("r-feb", DUNE.id, null))
        fails("nominate", broken)
        assertEquals(failed("Couldn't nominate that book. Try again."), model.nominate("r-feb", DUNE.id, null))
        restored()
        model.nominate("r-feb", DUNE.id, null)
        assertEquals(failed("You've used all your nominations for this round."), model.nominate("r-feb", "b-orlando", null))
        change { it.at(VoteStatus.Voting) }
        assertEquals(failed("Nominations are closed for this round."), model.nominate("r-feb", "b-orlando", null))
        assertEquals("and the page is at the next step", VoteStatus.Voting, model.open?.round?.status)
    }

    @Test fun `a lost answer about a book is looked up, now or at the next try`() = opened { model ->
        loses("nominate")
        assertEquals(Outcome.Saved, model.nominate("r-feb", DUNE.id, null))
        loses("withdraw")
        assertEquals(Outcome.Saved, model.withdraw(model.open!!.nominations.last().id))
        assertEquals(3, model.names()?.size)
        cuts("nominate")
        assertEquals(failed("Couldn't nominate that book. Try again."), model.nominate("r-feb", DUNE.id, null))
        restored()
        assertEquals(Outcome.Saved, model.nominate("r-feb", DUNE.id, null))
        assertEquals(1, there()!!.nominations.count { it.book == DUNE })
    }

    @Test fun `you take out your own, an admin anybody's, and what's out is out`() = opened(role = ClubRole.Member) { model ->
        assertEquals(failed("Couldn't take that book out. Try again."), model.withdraw("n-hild"))
        assertEquals(Outcome.Saved, model.withdraw("n-circe"))
        assertEquals("gone is what you wanted", Outcome.Saved, model.withdraw("n-circe"))
        role(ClubRole.Admin)
        assertEquals(Outcome.Saved, model.withdraw("n-hild"))
        fails("round", lost)
        assertEquals(Outcome.Saved, model.withdraw("n-matrix"))
        assertEquals("also when nothing can be asked after it", emptyList<String>(), model.names())
    }

    // Moving it on

    @Test fun `it opens, goes back without the votes, and closes with a winner`() = opened { model ->
        assertEquals(Outcome.Saved, model.advance(model.open!!.round))
        assertEquals(VoteStatus.Voting, model.open?.round?.status)
        model.cast(listOf("n-circe"))
        assertEquals(Outcome.Saved, model.goBack("r-feb"))
        assertEquals(VoteStatus.Nominating to emptyList<String>(), model.open?.round?.status to model.open?.ballot)
        model.advance(model.open!!.round)
        model.cast(listOf("n-circe", "n-hild"))
        service.asked.clear()
        assertEquals(Outcome.Saved, model.advance(model.open!!.round))
        assertEquals(null to CIRCE.id, model.open to model.now.last?.round?.winner)
        assertTrue("the club has it now", club.page.value.club!!.books.any { it.book == CIRCE })
    }

    @Test fun `a second tap doesn't skip a step, and another admin's is as good`() = opened { model ->
        val nominating = model.open!!.round
        model.advance(nominating)
        assertEquals(Outcome.Saved, model.advance(nominating))
        assertEquals(VoteStatus.Voting, model.open?.round?.status)
        loses("advanceRound")
        model.cast(listOf("n-circe"))
        assertEquals("a lost answer is looked up", Outcome.Saved, model.advance(model.open!!.round))
        assertNull(model.open)
    }

    @Test fun `why it stays where it is`() = opened { model ->
        change { it.copy(nominations = emptyList()) }
        assertEquals(failed("Nominate at least one book first."), model.advance(model.open!!.round))
        assertEquals("the books that are there", emptyList<String>(), model.names())
        service.withVote(VoteStatus.Voting, votesIn = 0)
        model.load()
        assertEquals(failed("Nobody has voted yet, so there's no winner to pick."), model.advance(model.open!!.round))
        fails("advanceRound", broken)
        assertEquals(failed("Couldn't move the round on. Try again."), model.advance(model.open!!.round))
        fails("advanceRound", lost)
        assertEquals(failed(BookActions.OFFLINE), model.advance(model.open!!.round))
        fails("reopenNominations", broken)
        assertEquals(failed("Couldn't go back to nominations. Try again."), model.goBack("r-feb"))
        fails("cancelRound", broken)
        assertEquals(failed("Couldn't cancel the round. Try again."), model.cancel("r-feb"))
        assertEquals("February pick", model.open?.round?.title)
    }

    @Test fun `who doesn't run the club anymore is told, and the page knows`() = opened { model ->
        role(ClubRole.Member)
        assertEquals(failed("Only club admins can do that."), model.advance(model.open!!.round))
        assertEquals(ClubRole.Member, club.page.value.club?.role)
        change { it.at(VoteStatus.Voting) }
        assertEquals(failed("Only club admins can do that."), model.goBack("r-feb"))
        assertEquals(failed("Only club admins can do that."), model.cancel("r-feb"))
    }

    @Test fun `a round that's canceled is gone, whoever did it`() = opened { model ->
        val round = model.open!!.round
        assertEquals(Outcome.Saved, model.cancel("r-feb"))
        assertEquals(null to "November pick", model.open to model.now.last?.round?.title)
        assertEquals(Outcome.Saved, model.cancel("r-feb"))
        assertEquals(failed("That round was canceled."), model.advance(round))
        assertEquals(failed("That round was canceled."), model.nominate("r-feb", DUNE.id, null))
        assertEquals(failed("That round was canceled."), model.goBack("r-feb"))
    }

    @Test fun `one that closed meanwhile isn't canceled`() = opened(VoteStatus.Voting, ballot = listOf("n-hild")) { model ->
        service.advanceRound("r-feb", VoteStatus.Voting)
        assertEquals(failed("Voting is closed already, so this round stays."), model.cancel("r-feb"))
        assertEquals(HILD.id, model.now.last?.round?.winner)
    }

    @Test fun `a step shows also when nothing can be asked after it`() = opened { model ->
        fails("round", lost)
        model.advance(model.open!!.round)
        assertEquals(VoteStatus.Voting, model.open?.round?.status)
        model.goBack("r-feb")
        assertEquals(VoteStatus.Nominating, model.open?.round?.status)
        model.cancel("r-feb")
        assertNull(model.open)
    }

    @Test fun `the books most of you want go in, into a new round or the open one`() = opened(VoteStatus.Closed) { model ->
        service.withWishes()
        assertEquals(Outcome.Saved, model.nominateTop(3))
        assertEquals("From our wishlists", model.open?.round?.title)
        assertEquals(failed("Every overlap is already nominated or a club book."), model.nominateTop(3))
        change { it.at(VoteStatus.Voting) }
        assertEquals(failed("Voting is already open. Close that round first."), model.nominateTop(3))
        fails("nominateTop", lost)
        assertEquals(failed(BookActions.OFFLINE), model.nominateTop(3))
        restored()
        role(ClubRole.Member)
        assertEquals(failed("Only club admins can start a vote."), model.nominateTop(3))
    }

    @Test fun `those are looked up too when the answer got lost`() = opened { model ->
        service.withWishes()
        loses("nominateTop")
        assertEquals(Outcome.Saved, model.nominateTop(3))
        assertTrue(model.names()!!.size > 3)
        fails("nominateTop", slow)
        assertEquals("nothing went in", failed("Couldn't add those books. Try again."), model.nominateTop(3))
    }

    // Your order

    private val all = listOf("n-circe", "n-hild", "n-matrix")

    @Test fun `your order is kept on the phone until you send it`() = opened(VoteStatus.Voting) { model ->
        assertEquals(emptyList<String>() to false, model.now.order to model.now.unsent)
        model.arrange(all)
        assertEquals(all to true, model.now.order to model.now.unsent)
        assertEquals(emptyList<String>(), asked("castBallot"))
        val later = model().apply { load() }
        assertEquals(all to true, later.now.order to later.now.unsent)
        assertEquals("of this account", emptyList<String>(), model("somebody-else").apply { load() }.now.order)
        assertEquals(Outcome.Saved, later.cast(all))
        assertEquals(Triple(all, all, false), Triple(there()?.ballot, later.now.order, later.now.unsent))
        assertEquals(2, later.open?.votesIn)
        service.castBallot("r-feb", listOf("n-hild"))
        assertEquals("nothing of it is left to hide what you sent elsewhere", listOf("n-hild"), model().apply { load() }.now.order)
    }

    @Test fun `back at the order you sent there's nothing to send`() = opened(VoteStatus.Voting, ballot = listOf("n-hild", "n-circe")) { model ->
        assertEquals(listOf("n-hild", "n-circe") to false, model.now.order to model.now.unsent)
        model.arrange(all)
        model.arrange(listOf("n-hild", "n-circe"))
        assertFalse(model.now.unsent)
        model.arrange(emptyList())
        assertEquals("none at all is an order too", emptyList<String>() to true, model.now.order to model.now.unsent)
        model.dropOrder()
        assertEquals(listOf("n-hild", "n-circe") to false, model.now.order to model.now.unsent)
        assertEquals(listOf("n-hild", "n-circe"), model().apply { load() }.now.order)
    }

    @Test fun `a vote from another phone shows when this one kept nothing`() = opened(VoteStatus.Voting) { model ->
        service.castBallot("r-feb", listOf("n-hild"))
        model.load()
        assertEquals(listOf("n-hild") to false, model.now.order to model.now.unsent)
        model.arrange(listOf("n-hild"))
        service.castBallot("r-feb", listOf("n-circe"))
        model.load()
        assertEquals("the one you sent is nothing to keep", listOf("n-circe") to false, model.now.order to model.now.unsent)
        model.arrange(all)
        service.castBallot("r-feb", listOf("n-matrix"))
        model.load()
        assertEquals("what you're at stays", all to true, model.now.order to model.now.unsent)
    }

    @Test fun `a book that left the round leaves your order, and another round starts with none`() = opened(VoteStatus.Voting) { model ->
        model.arrange(all)
        service.withdraw("n-hild")
        model.load()
        assertEquals(listOf("n-circe", "n-matrix"), model.now.order)
        change { it.copy(round = it.round.copy(id = "r-mar")) }
        model.load()
        assertEquals(emptyList<String>(), model.now.order)
        change { it.copy(round = it.round.copy(id = "r-feb")) }
        assertEquals("it's gone for good", emptyList<String>(), model().apply { load() }.now.order)
    }

    @Test fun `going back to nominations clears what you sent, and leaves what you didn't`() = opened(VoteStatus.Voting) { model ->
        model.arrange(all)
        model.goBack("r-feb")
        model.advance(model.open!!.round)
        assertEquals("this device keeps it", all to true, model.now.order to model.now.unsent)
        model.cast(all)
        model.goBack("r-feb")
        model.advance(model.open!!.round)
        assertEquals(emptyList<String>() to false, model.now.order to model.now.unsent)
    }

    @Test fun `a vote that isn't saved keeps your order`() = opened(VoteStatus.Voting) { model ->
        model.arrange(all)
        fails("castBallot", broken)
        assertEquals(failed("Couldn't save your vote. Try again."), model.cast(all))
        fails("castBallot", lost)
        assertEquals(failed(BookActions.OFFLINE), model.cast(all))
        assertEquals(all to true, model.now.order to model.now.unsent)
        restored()
        service.withdraw("n-hild")
        assertEquals(failed(BookVote.ballotError(BookVote.BOOKS_CHANGED)), model.cast(all))
        assertEquals("the page shows what's left of it", listOf("n-circe", "n-matrix") to 2, model.now.order to model.names()?.size)
        change { it.at(VoteStatus.Nominating) }
        assertEquals(failed("Voting isn't open right now."), model.cast(listOf("n-circe")))
        change { null }
        assertEquals(failed("That round was canceled."), model.cast(listOf("n-circe")))
    }

    @Test fun `a vote whose answer got lost is looked up`() = opened(VoteStatus.Voting) { model ->
        model.arrange(all)
        loses("castBallot")
        assertEquals(Outcome.Saved, model.cast(all))
        assertEquals(false to all, model.now.unsent to model.open?.ballot)
    }

    @Test fun `it's in also when nothing can be asked after it`() = opened(VoteStatus.Voting) { model ->
        model.arrange(all)
        fails("round", lost)
        assertEquals(Outcome.Saved, model.cast(all))
        assertEquals(Triple(all, false, 2), Triple(model.open?.ballot, model.now.unsent, model.open?.votesIn))
    }
}
