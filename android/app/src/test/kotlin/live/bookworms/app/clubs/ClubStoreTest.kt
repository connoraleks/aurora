package live.bookworms.app.clubs

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.builtins.serializer
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.InvitePreview
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.NOON
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.usage.Counted
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubWords
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The clubs you're in, and getting into one. */
class ClubStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withClubs()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private val counts = Counted()
    private var clock = NOON
    private fun store(userId: String = ME) = main.kept(ClubStore(service, copies, userId, notes, counts) { clock })

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")

    private fun opened(work: suspend CoroutineScope.(ClubStore) -> Unit) = runBlocking {
        val store = store().apply { load() }
        service.asked.clear()
        work(store)
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private val ClubStore.ids get() = lists.value!!.clubs.map { it.id }
    private val ClubStore.waiting get() = lists.value!!.invitations
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }
    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw lost }
    }

    // Loading

    @Test fun `your clubs, what each is up to, and who asked you into one`() = opened { store ->
        assertEquals(listOf("tide", "quiet"), store.ids)
        assertEquals("The Salt Road", store.lists.value!!.cards.getValue("tide").book?.title)
        assertEquals(listOf("i-moss"), store.waiting.map { it.id })
        assertNull(store.trouble.value)
    }

    @Test fun `what you read while it was being asked isn't new again`() = opened { store ->
        fun ClubStore.new() = lists.value!!.cards.getValue("tide").newComments
        for (answer in listOf({}, { throw broken })) {
            store.load(force = true)
            val hold = CompletableDeferred<Unit>()
            service.before = { if (it == "clubCards") { hold.await(); answer() } }
            service.asked.clear()
            val asking = launch { store.load(force = true) }
            until { "clubCards" in service.asked }
            store.seen("cb-salt")
            hold.complete(Unit)
            asking.join()
            assertEquals(0, store.new())
            service.before = {}
        }
        store.load(force = true)
        assertEquals("what came since is", 3, store.new())
    }

    @Test fun `nothing is known before the first answer`() = assertNull(store().lists.value)

    @Test fun `it asks again after ten seconds, or when you ask for it`() = opened { store ->
        store.load()
        assertTrue(service.asked.isEmpty())
        store.load(force = true)
        assertEquals(1, service.asked.count { it == "myClubs" })
        clock = clock.plusSeconds(10)
        store.load()
        assertEquals(2, service.asked.count { it == "myClubs" })
    }

    @Test fun `last time's clubs show first`() = runBlocking {
        store().load()
        delay(50)
        val answer = CompletableDeferred<Unit>()
        service.clubs = service.clubs.take(1)
        service.before = { if (it == "myClubs") answer.await() }
        val store = store()
        val loading = async { store.load() }
        until { store.lists.value != null }
        assertEquals(listOf("tide", "quiet"), store.ids)
        answer.complete(Unit)
        loading.await()
        assertEquals(listOf("tide"), store.ids)
    }

    @Test fun `without a connection the last copy says it may be old, and with nothing there's nothing`() = runBlocking {
        fails("", lost)
        val first = store().apply { load() }
        assertNull(first.lists.value)
        assertEquals(Old.Offline, first.trouble.value)
        service.before = {}
        first.load()
        assertNull(first.trouble.value)
        delay(50)
        fails("", broken)
        val second = store().apply { load() }
        assertEquals(listOf("tide", "quiet"), second.ids)
        assertEquals(Old.Failed, second.trouble.value)
    }

    @Test fun `invitations may fail alone and stay as they were`() = opened { store ->
        fails("clubInvitations", broken)
        service.clubs = service.clubs.take(1)
        store.load(force = true)
        assertEquals(listOf("tide"), store.ids)
        assertEquals(1, store.waiting.size)
        assertNull(store.trouble.value)
    }

    @Test fun `what your clubs are up to may fail alone, stays as it was, and says that it's old`() = opened { store ->
        fails("clubCards", broken)
        service.clubs = service.clubs.take(1)
        store.load(force = true)
        assertEquals(listOf("tide"), store.ids)
        assertEquals("The Salt Road", store.lists.value!!.cards.getValue("tide").book?.title)
        assertEquals(Old.Failed, store.trouble.value)
    }

    @Test fun `another account never sees them`() = opened {
        fails("", lost)
        assertNull(store("another").apply { load() }.lists.value)
    }

    // Gone

    @Test fun `a club you're not in anymore is told once, and what the phone kept of it goes`() = opened { store ->
        copies.write(ME, ClubStore.pageOf("quiet"), String.serializer(), "its page")
        val gone = mutableListOf<String>()
        val hearing = launch { store.gone.collect { gone += it.id } }
        service.clubs = service.clubs.take(1)
        store.load(force = true)
        store.load(force = true)
        until { gone.isNotEmpty() }
        assertEquals(listOf("quiet"), gone)
        assertNull(copies.read(ME, ClubStore.pageOf("quiet"), String.serializer()))
        hearing.cancel()
    }

    @Test fun `one you left while the app was closed is told too`() = runBlocking {
        store().load()
        delay(50)
        service.clubs = service.clubs.take(1)
        val store = store().apply { load() }
        val gone = mutableListOf<String>()
        val hearing = launch { store.gone.collect { gone += it.words } }
        until { gone == listOf("You're not in Quiet Pages anymore.") }
        hearing.cancel()
    }

    @Test fun `nobody says you left when they couldn't be asked`() = opened { store ->
        val gone = mutableListOf<String>()
        val hearing = launch { store.gone.collect { gone += it.id } }
        fails("myClubs", lost)
        store.load(force = true)
        delay(20)
        assertTrue(gone.isEmpty())
        assertEquals(listOf("tide", "quiet"), store.ids)
        hearing.cancel()
    }

    // Starting

    @Test fun `a club you start is there when you're told, and counts once`() = opened { store ->
        assertEquals(Made.Club("club-Night Owls"), store.create("  Night Owls ", "  We read late.\n"))
        assertTrue("createClub Night Owls, We read late." in service.asked)
        assertEquals(listOf("tide", "quiet", "club-Night Owls"), store.ids)
        assertEquals(listOf("Club.joined · created"), counts.signals)
    }

    @Test fun `without words about it there are none`() = opened { store ->
        store.create("Night Owls", "  ")
        assertTrue("createClub Night Owls, null" in service.asked)
    }

    @Test fun `two taps make one club`() = opened { store ->
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("createClub")) gate.await() }
        val first = async { store.create("Night Owls", "") }
        until { service.asked.any { it.startsWith("createClub") } }
        assertEquals(Made.Busy, store.create("Night Owls", ""))
        gate.complete(Unit)
        assertEquals(Made.Club("club-Night Owls"), first.await())
        assertEquals(1, service.asked.count { it.startsWith("createClub") })
    }

    @Test fun `when the answer to a new club is lost, it's looked for`() = opened { store ->
        loses("createClub")
        assertEquals(Made.Club("club-Night Owls"), store.create("Night Owls", ""))
        assertEquals(1, service.asked.count { it.startsWith("createClub") })
        assertEquals(1, counts.signals.size)
    }

    @Test fun `when it can't be looked for either, trying again finds it before it makes another`() = opened { store ->
        service.after = { if (it.startsWith("createClub")) { fails("", lost); throw lost } }
        assertEquals(Made.Failed(BookActions.OFFLINE), store.create("Night Owls", ""))
        assertEquals("still not known", Made.Failed(BookActions.OFFLINE), store.create("Night Owls", ""))
        service.before = {}
        service.after = {}
        assertEquals(Made.Club("club-Night Owls"), store.create("Night Owls", ""))
        assertEquals(1, service.asked.count { it.startsWith("createClub") })
    }

    @Test fun `trying again under another name says that the first one was made, and only then makes another`() = opened { store ->
        service.after = { if (it.startsWith("createClub")) { fails("", lost); throw lost } }
        assertEquals(Made.Failed(BookActions.OFFLINE), store.create("Nigth Owls", ""))
        service.before = {}
        service.after = {}
        store.load(force = true)
        assertEquals(Made.Failed("Nigth Owls was created after all. Tap Create club again to start this one too."), store.create("Night Owls", ""))
        assertEquals(1, service.asked.count { it.startsWith("createClub") })
        assertEquals(Made.Club("club-Night Owls"), store.create("Night Owls", ""))
    }

    @Test fun `one that was never made doesn't stand in the way of another`() = opened { store ->
        service.before = { throw lost }
        assertEquals(Made.Failed(BookActions.OFFLINE), store.create("Nigth Owls", ""))
        service.before = {}
        assertEquals(Made.Club("club-Night Owls"), store.create("Night Owls", ""))
        assertEquals(listOf("tide", "quiet", "club-Night Owls"), store.ids)
    }

    @Test fun `a club of that name you had before isn't the new one`() = opened { store ->
        fails("createClub", lost)
        assertEquals(Made.Failed(BookActions.OFFLINE), store.create("Quiet Pages", ""))
    }

    @Test fun `one that's refused says so`() = opened { store ->
        fails("createClub", broken)
        assertEquals(Made.Failed("Couldn't create the club. Try again."), store.create("Night Owls", ""))
        assertTrue(counts.signals.isEmpty())
    }

    // Joining

    private fun invited(code: String = "ABCDE23456", clubId: String = "moss") {
        service.invites = mapOf(code to InvitePreview(clubId, "Moss & Ink", 4, ClubRole.Member))
    }

    @Test fun `a code joins its club, which is there then`() = opened { store ->
        invited()
        assertEquals(Made.Club("moss"), store.join("ABCDE23456", "moss"))
        assertTrue("moss" in store.ids)
        assertEquals(listOf("Club.joined · invite link"), counts.signals)
    }

    @Test fun `when the answer is lost, whether you're in it is looked up`() = opened { store ->
        invited()
        loses("redeemInvite")
        assertEquals(Made.Club("moss"), store.join("ABCDE23456", "moss"))
        assertEquals(1, service.asked.count { it.startsWith("redeemInvite") })
    }

    @Test fun `a code your own lost answer used up still lands you in its club`() = opened { store ->
        invited()
        service.after = { if (it.startsWith("redeemInvite")) { fails("", lost); throw lost } }
        assertEquals(Made.Failed(BookActions.OFFLINE), store.join("ABCDE23456", "moss"))
        service.after = {}
        service.invites = emptyMap()
        fails("myClubs", lost)
        assertEquals("nobody knows yet", Made.Failed(BookActions.OFFLINE), store.join("ABCDE23456", "moss"))
        service.before = {}
        assertEquals(Made.Club("moss"), store.join("ABCDE23456", "moss"))
        assertEquals(listOf("Club.joined · invite link"), counts.signals)
    }

    @Test fun `a code that ran out meanwhile says so, and one that isn't heard says you're offline`() = opened { store ->
        assertEquals(Made.Failed("Couldn't join with that invite. It may have just expired."), store.join("ABCDE23456", "moss"))
        invited()
        fails("redeemInvite", lost)
        assertEquals(Made.Failed(BookActions.OFFLINE), store.join("ABCDE23456", "moss"))
        assertTrue(counts.signals.isEmpty())
    }

    // Invitations

    @Test fun `yes to an invitation puts you in the club, and it waits no more`() = opened { store ->
        val invitation = store.waiting.single()
        assertEquals(Outcome.Saved, store.answer(invitation, accept = true))
        assertTrue("moss" in store.ids)
        assertTrue(store.waiting.isEmpty())
        assertEquals(listOf("Club.joined · in-app invite"), counts.signals)
        assertNull(notes.now.value)
    }

    @Test fun `while it's being answered it says which, and a second tap does nothing`() = opened { store ->
        val invitation = store.waiting.single()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answerInvitation")) gate.await() }
        val first = async { store.answer(invitation, accept = true) }
        until { store.answering.value == mapOf("i-moss" to true) }
        assertEquals(Outcome.Busy, store.answer(invitation, accept = false))
        gate.complete(Unit)
        first.await()
        assertTrue(store.answering.value.isEmpty())
    }

    @Test fun `no can be taken back from the note`() = opened { store ->
        store.answer(store.waiting.single(), accept = false)
        assertTrue(store.waiting.isEmpty())
        assertEquals("Declined. Moss & Ink can invite you again in a week.", notes.now.value?.text)
        assertTrue(counts.signals.isEmpty())
        notes.undo()
        until { store.waiting.size == 1 }
        assertTrue("undoDecline i-moss" in service.asked)
    }

    @Test fun `no that couldn't be taken back says so`() = opened { store ->
        store.answer(store.waiting.single(), accept = false)
        fails("undoDecline", broken)
        notes.undo()
        until { notes.now.value?.text == BookActions.DIDNT_SAVE }
        assertTrue(store.waiting.isEmpty())
    }

    @Test fun `when the answer to taking it back is lost, it's looked for`() = opened { store ->
        store.answer(store.waiting.single(), accept = false)
        loses("undoDecline")
        notes.undo()
        until { store.waiting.size == 1 }
        assertNull(notes.now.value)
    }

    @Test fun `one that isn't open anymore says so and goes`() = opened { store ->
        val invitation = store.waiting.single()
        service.invitations = emptyList()
        assertEquals(Outcome.Failed(ClubWords.INVITE_GONE), store.answer(invitation, accept = true))
        assertTrue(store.waiting.isEmpty())
    }

    @Test fun `when the answer is lost, what came of it is looked up`() = opened { store ->
        loses("answerInvitation")
        assertEquals(Outcome.Saved, store.answer(store.waiting.single(), accept = true))
        assertTrue("moss" in store.ids)
        assertEquals(1, service.asked.count { it.startsWith("answerInvitation") })
    }

    @Test fun `yes that was lost lands you in the club when you say it again`() = opened { store ->
        val invitation = store.waiting.single()
        service.after = { if (it.startsWith("answerInvitation")) { fails("", lost); throw lost } }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.answer(invitation, accept = true))
        service.after = {}
        fails("myClubs", lost)
        assertEquals("nobody knows yet", Outcome.Failed(BookActions.OFFLINE), store.answer(invitation, accept = true))
        assertEquals(listOf(invitation), store.waiting)
        service.before = {}
        assertEquals(Outcome.Saved, store.answer(invitation, accept = true))
        assertTrue("moss" in store.ids)
        assertTrue(store.waiting.isEmpty())
        assertEquals(listOf("Club.joined · in-app invite"), counts.signals)
    }

    @Test fun `no is looked up too`() = opened { store ->
        loses("answerInvitation")
        assertEquals(Outcome.Saved, store.answer(store.waiting.single(), accept = false))
        assertTrue(store.waiting.isEmpty())
        assertEquals("Declined. Moss & Ink can invite you again in a week.", notes.now.value?.text)
    }

    @Test fun `without a connection it waits on`() = opened { store ->
        fails("", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.answer(store.waiting.single(), accept = false))
        assertEquals(1, store.waiting.size)
        assertNull(notes.now.value)
    }

    @Test fun `whether you run a club is asked anew each time`() = opened { store ->
        assertEquals(listOf(true, false, false), listOf("tide", "quiet", "moss").map { store.runs(it) })
        service.clubs = service.clubs.map { it.copy(role = ClubRole.Member) }
        assertEquals(false, store.runs("tide"))
        fails("myClubs", BackendError(null, "offline", ""))
        assertNull(store.runs("tide"))
    }

    @Test fun `getting into a club may have earned you something`() = opened { store ->
        invited()
        val saves = mutableListOf<Unit>()
        val hearing = launch { notes.saves.collect { saves += it } }
        delay(5)
        store.join("ABCDE23456", "moss")
        until { saves.size == 1 }
        hearing.cancel()
    }
}
