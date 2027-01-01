package live.bookworms.app.friends

import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.BuddyRole
import live.bookworms.rules.BuddySchedule
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The books you read together with friends, as every page has them. */
class BuddyStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withBuddies()
    private var time: Instant = NOON
    private val moves = MutableSharedFlow<Unit>()
    private val told = Notes()
    private val friends by lazy { FriendStore(service, copiesIn(folder.root), ME, Notes()) { time } }
    private val store by lazy { BuddyStore(service, friends, ME, told, moves) { time } }
    private val ids get() = store.mine.value.reads?.map { it.id }
    private fun one(id: String = "b-salt") = store.opened.value[id]
    private fun members(id: String = "b-salt") = one(id)?.read?.members?.map { it.person.id }

    private val lost = BackendError(504, "timeout", "")
    private val offline = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val again = Outcome.Failed("That didn't go through. Try again.")
    private val unreached = Outcome.Failed(BookActions.OFFLINE)

    private fun refuses(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    /** It's done, and nobody hears of it. Then [also] can't be asked either. */
    private fun loses(part: String, also: String = "-") {
        service.before = { if (it.startsWith(also) && service.asked.any { asked -> asked.startsWith(part) }) throw lost }
        service.after = { if (it.startsWith(part)) throw lost }
    }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun somebody(vararg ids: String) = ids.map { service.somebody(it) }

    @Test fun `those you're in and those you're asked into`() = runBlocking {
        assertEquals(KnownBuddies(), store.mine.value)
        store.load()
        assertEquals(listOf("b-emma", "b-salt"), ids)
        assertNull(one())
        store.open("b-salt")
        assertEquals(listOf(ME, "ana", "leo"), members())
        assertNull("each has its own", one("b-emma"))
    }

    @Test fun `what can't be asked isn't nothing, and what came stays`() = runBlocking {
        refuses("", broken)
        store.load()
        store.open("b-salt")
        assertEquals(KnownBuddies(null, Old.Failed) to KnownBuddyRead(null, Old.Failed), store.mine.value to one())
        service.before = {}
        store.load()
        store.open("b-salt")
        assertEquals(listOf(null, null), listOf(store.mine.value.old, one()!!.old))
        refuses("", offline)
        store.load(force = true)
        store.open("b-salt")
        assertEquals(2 to Old.Offline, ids!!.size to store.mine.value.old)
        assertEquals(3 to Old.Offline, members()!!.size to one()!!.old)
    }

    @Test fun `what was just asked isn't asked again, unless it has to be`() = runBlocking {
        store.load()
        store.load()
        assertEquals(1, asked("buddyReads").size)
        time += FriendStore.GAP
        store.load()
        store.load(force = true)
        assertEquals(3, asked("buddyReads").size)
    }

    @Test fun `one that isn't open to you anymore is closed, and off the lists`() = runBlocking {
        store.load()
        store.open("b-salt")
        service.buddyReads = service.buddyReads.filter { it.id != "b-salt" }
        store.open("b-salt")
        assertEquals(KnownBuddyRead(closed = true), one())
        assertEquals(listOf("b-emma"), ids)
    }

    @Test fun `one that ended can still be looked at`() = runBlocking {
        store.load()
        service.buddyReads = service.buddyReads.map { it.copy(ended = true) }
        store.open("b-salt")
        assertEquals(true, one()!!.read!!.ended)
        assertEquals(listOf("b-emma"), ids)
    }

    @Test fun `a page and the lists never tell two stories`() = runBlocking {
        store.load()
        store.open("b-salt")
        service.buddyReads = service.buddyReads.map { if (it.id == "b-salt") it.copy(ends = "2027-02-01") else it }
        store.open("b-salt")
        assertEquals("2027-02-01", store.mine.value.reads!!.last().ends)
        service.buddyReads = service.buddyReads.map { if (it.id == "b-salt") it.copy(ends = "2027-02-08") else it }
        store.load(force = true)
        assertEquals("2027-02-08", one()!!.read!!.ends)
    }

    @Test fun `what the list has of one is there while the rest is asked`() = runBlocking {
        store.load()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it == "buddyRead b-salt") held.await() }
        val going = async(start = CoroutineStart.UNDISPATCHED) { store.open("b-salt") }
        main.after(1)
        assertEquals("b-salt", one()?.read?.id)
        held.complete(Unit)
        going.await()
    }

    @Test fun `once your books change, where you are is asked again`() = runBlocking {
        moves.emit(Unit)
        assertEquals("nothing was ever asked", emptyList<String>(), service.asked)
        store.open("b-salt")
        service.asked.clear()
        moves.emit(Unit)
        assertEquals(listOf("buddyRead b-salt"), service.asked)
        store.load()
        service.asked.clear()
        moves.emit(Unit)
        assertEquals("all of them at once", listOf("buddyReads"), service.asked)
        service.buddyReads = emptyList()
        moves.emit(Unit)
        service.asked.clear()
        moves.emit(Unit)
        assertEquals("with none nobody asks", emptyList<String>(), asked("buddyReads"))
    }

    @Test fun `whoever you block is out of all of them at once, by name too`() = runBlocking {
        friends.load()
        store.load()
        store.open("b-salt")
        store.open("b-emma")
        val truth = service.buddyReads
        friends.block(service.somebody("ana"))
        assertEquals(listOf(ME, "leo"), members())
        assertEquals(listOf(ME, "priya"), members("b-emma"))
        assertEquals("who asked you isn't named", listOf(null, null), listOf(one("b-emma")!!.read!!.invitedBy, store.mine.value.reads!!.first().invitedBy))
        // The database hasn't heard of it yet, as an answer that was on its way.
        service.blockedIds = emptyList()
        service.buddyReads = truth
        store.load(force = true)
        store.open("b-salt")
        assertEquals("nor by a late answer", listOf(ME, "leo"), members())
        service.blockedIds = listOf("ana")
        friends.block(service.somebody("priya"))
        assertEquals("an invitation from nobody you see isn't one", listOf("b-salt"), ids)
        assertEquals(KnownBuddyRead(closed = true), one("b-emma"))
        friends.block(service.somebody("leo"))
        assertEquals("one you're in stays", listOf(ME), members())
    }

    // Starting

    private var begun = mutableListOf<String>()
    private suspend fun start(vararg with: String, book: String = "road", starts: String? = null, ends: String? = null) = store.start(book, with.toList(), starts, ends) { begun += it }

    @Test fun `starts one and has it ready`() = runBlocking {
        store.load()
        assertEquals(Outcome.Saved, start("ana", "leo", starts = "2026-12-31", ends = "2027-01-27"))
        assertEquals(listOf("startBuddyRead road [ana, leo] 2026-12-31 2027-01-27"), asked("startBuddyRead"))
        assertEquals(listOf("buddy-3"), begun)
        assertEquals(listOf(ME, "ana", "leo"), members("buddy-3"))
        assertEquals("under the invitations", listOf("b-emma", "buddy-3", "b-salt"), ids)
    }

    @Test fun `one whose answer got lost began once`() = runBlocking {
        loses("startBuddyRead")
        assertEquals(Outcome.Saved, start("ana"))
        assertEquals(listOf("buddy-3"), begun)
        assertEquals(1, asked("startBuddyRead").size)
    }

    @Test fun `one nobody can tell about is looked for at the next try`() = runBlocking {
        loses("startBuddyRead", also = "buddyReads")
        assertEquals(again, start("ana"))
        assertEquals(emptyList<String>(), begun)
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, start("ana", "leo"))
        assertEquals("with others picked since it's still the same one", listOf("buddy-3"), begun)
        assertEquals(1, asked("startBuddyRead").size)
        assertEquals("That buddy read had already started. You can change it here.", told.now.value?.text)
        assertEquals("another one is another one", Outcome.Saved, start("leo"))
        assertEquals(2, asked("startBuddyRead").size)
    }

    @Test fun `one that never arrived is started at the next try`() = runBlocking {
        service.before = { if (it.startsWith("startBuddyRead")) throw offline }
        assertEquals(unreached, start("ana"))
        service.before = {}
        assertEquals(Outcome.Saved, start("ana"))
        assertEquals(listOf("buddy-3") to null, begun to told.now.value)
    }

    @Test fun `an older one of the same book isn't taken for the new one`() = runBlocking {
        service.before = { if (it.startsWith("startBuddyRead")) throw lost }
        assertEquals(again, start("ana", book = "salt"))
        assertEquals(emptyList<String>(), begun)
    }

    @Test fun `what the database turns down is said in its words`() = runBlocking {
        refuses("startBuddyRead", BackendError(400, "P0001", "", forReader = "You can be in ten buddy reads at once. Leave one first."))
        assertEquals(Outcome.Failed("You can be in ten buddy reads at once. Leave one first."), start("ana"))
        refuses("buddyReads", offline)
        assertEquals("without knowing what there was nothing is started", unreached, start("ana"))
        assertEquals(1, asked("startBuddyRead").size)
    }

    // Answering and leaving

    @Test fun `joins one`() = runBlocking {
        store.load()
        store.open("b-emma")
        assertEquals(listOf(null, null), one("b-emma")!!.read!!.members.drop(1).map { it.percent })
        assertEquals(Outcome.Saved, store.answer("b-emma", true))
        assertEquals(true to listOf(10.0, 35.0), one("b-emma")!!.read!!.let { it.joined to it.members.drop(1).map { one -> one.percent } })
        assertEquals(listOf(true, true), store.mine.value.reads!!.map { it.joined })
    }

    @Test fun `turns one down`() = runBlocking {
        store.load()
        assertEquals(Outcome.Saved, store.answer("b-emma", false))
        assertEquals(listOf("b-salt"), ids)
    }

    @Test fun `leaves one`() = runBlocking {
        store.load()
        store.open("b-salt")
        assertEquals(Outcome.Saved, store.leave("b-salt"))
        assertEquals(listOf("b-emma") to KnownBuddyRead(closed = true), ids to one())
    }

    @Test fun `what was saved shows also when nothing can be asked after it`() = runBlocking {
        store.load()
        store.open("b-emma")
        service.before = { if (it.startsWith("buddyRead") && asked("answerBuddyRead").isNotEmpty()) throw offline }
        assertEquals(Outcome.Saved, store.answer("b-emma", true))
        assertEquals(true to Old.Offline, one("b-emma")!!.let { it.read!!.joined to it.old })
        assertEquals(true, one("b-emma")!!.read!!.members.find { it.person.id == ME }!!.joined)
        assertEquals(listOf(true, true), store.mine.value.reads!!.map { it.joined })
        assertEquals(Outcome.Saved, store.leave("b-salt"))
        assertEquals(listOf("b-emma"), ids)
    }

    @Test fun `an answer that got lost is looked for`() = runBlocking {
        store.load()
        loses("answerBuddyRead")
        assertEquals(Outcome.Saved, store.answer("b-emma", true))
        loses("leaveBuddyRead")
        assertEquals(Outcome.Saved, store.leave("b-salt"))
        assertEquals(1 to 1, asked("answerBuddyRead").size to asked("leaveBuddyRead").size)
        loses("leaveBuddyRead", also = "buddyRead")
        assertEquals(again, store.leave("b-emma"))
    }

    @Test fun `an answer you gave elsewhere is the answer`() = runBlocking {
        store.load()
        service.buddyReads = service.buddyReads.map { it.copy(joined = true) }
        assertEquals(Outcome.Saved, store.answer("b-emma", true))
        service.buddyReads = emptyList()
        assertEquals("and one that's gone can't be joined", Outcome.Failed("That buddy read isn't open to you anymore."), store.answer("b-emma", true))
        assertEquals(listOf("b-salt"), ids)
        assertEquals(Outcome.Saved, store.leave("b-salt"))
    }

    @Test fun `one nobody had asked about yet can be changed too`() = runBlocking {
        assertEquals(Outcome.Saved, store.answer("b-emma", true))
        assertEquals(true, one("b-emma")?.read?.joined)
    }

    @Test fun `a no leaves it as it was`() = runBlocking {
        store.load()
        refuses("answerBuddyRead", broken)
        assertEquals(again, store.answer("b-emma", true))
        refuses("answerBuddyRead", offline)
        assertEquals(unreached, store.answer("b-emma", false))
        assertEquals(listOf("b-emma", "b-salt"), ids)
    }

    @Test fun `a second tap does nothing`() = runBlocking {
        store.load()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answerBuddyRead b-emma true")) held.await() }
        val going = async(start = CoroutineStart.UNDISPATCHED) { store.answer("b-emma", true) }
        main.after(1)
        assertEquals(Outcome.Busy, store.answer("b-emma", false))
        assertEquals("another one isn't held up", Outcome.Saved, store.leave("b-salt"))
        held.complete(Unit)
        assertEquals(Outcome.Saved, going.await())
    }

    // Hosts

    @Test fun `asks more friends in`() = runBlocking {
        service.friendIds += "priya"
        store.load()
        store.open("b-salt")
        assertEquals(Outcome.Saved, store.invite("b-salt", somebody("priya")))
        assertEquals("Invited 1 friend.", told.now.value?.text)
        assertEquals(listOf(ME, "ana", "leo", "priya"), members())
    }

    @Test fun `who was taken out can't be asked in again, and that's said`() = runBlocking {
        service.friendIds += "priya"
        store.open("b-salt")
        assertEquals(Outcome.Saved, store.remove("b-salt", "leo"))
        assertEquals(listOf(ME, "ana"), members())
        assertEquals(Outcome.Failed("Leo Park can't be invited to this one."), store.invite("b-salt", somebody("leo")))
        assertEquals(Outcome.Failed("Invited 1 friend. Leo Park can't be invited to this one."), store.invite("b-salt", somebody("leo", "priya")))
        assertNull(told.now.value)
        refuses("buddyRead", offline)
        assertEquals("when it can't be looked at the database's yes counts", Outcome.Saved, store.invite("b-salt", somebody("leo")))
    }

    @Test fun `friends whose invitation got lost are looked for`() = runBlocking {
        service.friendIds += "priya"
        loses("inviteToBuddyRead")
        assertEquals(Outcome.Saved, store.invite("b-salt", somebody("priya")))
        assertEquals("Invited 1 friend.", told.now.value?.text)
        refuses("inviteToBuddyRead", BackendError(400, "P0001", "", forReader = "A buddy read holds 20 readers. For a bigger group, start a club."))
        assertEquals(Outcome.Failed("A buddy read holds 20 readers. For a bigger group, start a club."), store.invite("b-salt", somebody("tom")))
    }

    @Test fun `names a co-host and takes that back`() = runBlocking {
        store.open("b-salt")
        fun role() = one()!!.read!!.members.find { it.person.id == "ana" }!!.role
        assertEquals(Outcome.Saved, store.cohost("b-salt", "ana", true))
        assertEquals(BuddyRole.CoHost, role())
        loses("setBuddyCohost")
        assertEquals(Outcome.Saved, store.cohost("b-salt", "ana", false))
        assertEquals(BuddyRole.Reader, role())
        service.after = {}
        assertEquals("only who joined can be one", Outcome.Failed("That buddy read isn't open to you anymore."), store.cohost("b-salt", "leo", true))
    }

    @Test fun `sets the days and the weeks, and clears them`() = runBlocking {
        store.open("b-salt")
        val weeks = BuddySchedule.split("2026-12-31", "2027-01-13", chaptersOf(10)).map { it.copy(label = " ${it.label} ") }
        loses("setBuddySchedule")
        assertEquals(Outcome.Saved, store.schedule("b-salt", "2026-12-31", "2027-01-13", weeks))
        assertEquals(listOf("2026-12-31", "2027-01-13", 2), one()!!.read!!.run { listOf(starts, ends, this.weeks.size) })
        service.after = {}
        refuses("buddyRead", offline)
        assertEquals(Outcome.Saved, store.schedule("b-salt", null, null, emptyList()))
        assertEquals("also when nothing can be asked after it", listOf(null, null, 0), one()!!.read!!.run { listOf(starts, ends, this.weeks.size) })
    }

    @Test fun `what you may do is looked at again after a no`() = runBlocking {
        store.open("b-salt")
        service.buddyReads = service.buddyReads.map { it.copy(role = BuddyRole.Reader) }
        assertEquals(Outcome.Failed("Only the hosts can change that."), store.remove("b-salt", "ana"))
        assertEquals(false, one()!!.read!!.hosting)
        service.buddyReads = emptyList()
        assertEquals(Outcome.Failed("Only the hosts can change that."), store.schedule("b-salt", null, null, emptyList()))
        assertEquals(KnownBuddyRead(closed = true), one())
    }
}
