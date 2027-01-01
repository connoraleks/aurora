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
import live.bookworms.rules.CopyState
import live.bookworms.rules.Lending
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The paper books that are out, home or waited for, as every page has them. */
class LendingStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withLending()
    private var time: Instant = NOON
    private var refreshed = 0
    private val moves = MutableSharedFlow<Unit>()
    private val told = Notes()
    private val friends by lazy { FriendStore(service, copiesIn(folder.root), ME, Notes()) { time } }
    private val store by lazy { LendingStore(service, friends, told, moves, { refreshed++ }) { time } }

    private val mine get() = store.mine.value
    private fun yours(id: String) = mine.lending?.find { it.copyId == id }
    private val borrowed get() = mine.borrowing?.map { it.id }
    private val shelf get() = store.shelf.value
    private fun theirs(id: String) = shelf.copies?.find { it.copyId == id }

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
    private suspend fun knowAll() { store.load(); store.loadShelf(); service.asked.clear() }

    // What's known

    @Test fun `what you lend, what you have or asked for, and what friends would lend`() = runBlocking {
        assertEquals(KnownLoans() to KnownShelf(), mine to shelf)
        knowAll()
        assertEquals(listOf("lantern", "comet"), mine.lending?.map { it.copyId })
        assertEquals(listOf("l-pear", "r-salt"), borrowed)
        assertEquals(listOf("leo-pear", "ana-orchard", "ana-salt"), shelf.copies?.map { it.copyId })
        assertNull(store.free.value.books)
        store.loadFree()
        assertEquals(listOf("Emma", "The Time Machine"), store.free.value.books?.map { it.book.title })
        assertEquals("your library was asked already", 0, refreshed)
    }

    @Test fun `what can't be asked isn't nothing, and what came stays`() = runBlocking {
        refuses("", broken)
        knowAll()
        store.loadFree()
        assertEquals(listOf(KnownLoans(old = Old.Failed), KnownShelf(old = Old.Failed), KnownFree(old = Old.Failed)), listOf(mine, shelf, store.free.value))
        service.before = {}
        knowAll()
        store.loadFree()
        assertEquals(listOf(null, null, null), listOf(mine.old, shelf.old, store.free.value.old))
        refuses("", offline)
        store.load(force = true)
        store.loadShelf(force = true)
        assertEquals(2 to Old.Offline, mine.lending!!.size to mine.old)
        assertEquals(3 to Old.Offline, shelf.copies!!.size to shelf.old)
    }

    @Test fun `one of the two that can't be asked doesn't take the other with it`() = runBlocking {
        refuses("myBorrowing", broken)
        store.load()
        assertEquals(listOf(2, null, Old.Failed), listOf(mine.lending?.size, mine.borrowing, mine.old))
    }

    @Test fun `what was just asked isn't asked again, unless it has to be`() = runBlocking {
        repeat(2) { store.load(); store.loadShelf(); store.loadFree() }
        assertEquals(listOf(1, 1, 1, 1), listOf("myLending", "myBorrowing", "friendsLending", "freeToShare").map { asked(it).size })
        time += FriendStore.GAP
        store.load()
        store.loadShelf()
        store.load(force = true)
        store.loadShelf(force = true)
        assertEquals(listOf(3, 3, 3), listOf("myLending", "myBorrowing", "friendsLending").map { asked(it).size })
    }

    @Test fun `the copies of one book are asked for apart, in any edition`() = runBlocking {
        store.loadOffers(ORCHARD.id)
        assertEquals(listOf("friendsLending book-orchard"), asked("friendsLending"))
        assertEquals(listOf("ana-orchard"), store.offers.value[ORCHARD.id]?.copies?.map { it.copyId })
        assertNull("that isn't the whole shelf", shelf.copies)
        assertNull(store.offers.value[PEAR.id])
        store.loadOffers(ORCHARD.id)
        assertEquals(1, asked("friendsLending").size)
    }

    @Test fun `asked again when your books change, if there's something`() = runBlocking {
        store.load()
        service.asked.clear()
        moves.emit(Unit)
        assertEquals(1, asked("myLending").size)
        assertEquals(emptyList<String>(), asked("friendsLending"))
        service.lending = emptyList()
        service.borrowing = emptyList()
        store.load(force = true)
        service.asked.clear()
        moves.emit(Unit)
        assertEquals(emptyList<String>(), service.asked)
    }

    @Test fun `asked again when your friends change`() = runBlocking {
        friends.load(force = true)
        knowAll()
        service.friendIds -= "ana"
        service.friendsLend = service.friendsLend.filter { it.owner.id != "ana" }
        friends.load(force = true)
        assertEquals(listOf("leo-pear"), shelf.copies?.map { it.copyId })
        assertEquals(1, asked("myLending").size)
    }

    @Test fun `a book a friend handed you, or took back, is in your library or out of it`() = runBlocking {
        store.load()
        assertEquals(0, refreshed)
        service.borrowing = service.borrowing.map { if (it.id == "r-salt") it.copy(lent = true) else it }
        store.load(force = true)
        assertEquals(1, refreshed)
        store.load(force = true)
        assertEquals(1, refreshed)
        service.borrowing = service.borrowing.filter { it.id != "l-pear" }
        store.load(force = true)
        assertEquals(2, refreshed)
    }

    // Somebody you block

    @Test fun `whoever you block is gone from all of it at once, and a book that's out stays out`() = runBlocking {
        knowAll()
        service.before = { if (it.startsWith("my") || it.startsWith("friendsLending")) throw offline }
        for (id in listOf("leo", "ana")) friends.block(service.somebody(id))
        yours("lantern")!!.loan!!.let { loan -> assertEquals(listOf(null, null, "2027-01-09"), listOf(loan.person, loan.percent, loan.dueOn)) }
        assertEquals(emptyList<Any>(), yours("comet")!!.waiting)
        assertEquals(emptyList<String>(), borrowed)
        assertEquals(emptyList<Any>(), shelf.copies)
    }

    @Test fun `somebody you block who has or waits for a friend's book is a friend of theirs`() = runBlocking {
        service.friendsLend = service.friendsLend.map { if (it.copyId == "ana-salt") it.copy(waiting = listOf(service.waiter("ines")) + it.waiting) else it }
        knowAll()
        service.before = { if (it.startsWith("my") || it.startsWith("friendsLending")) throw offline }
        for (id in listOf("ines", "priya")) friends.block(service.somebody(id))
        val salt = theirs("ana-salt")!!
        assertEquals(listOf(null, null, CopyState.Out, 3), listOf(salt.holder, salt.percent, salt.state, salt.waiting.size))
        assertNull(salt.waiting.first().person)
    }

    // Lending yours

    @Test fun `a copy goes on your lending shelf, changes, and comes off it`() = runBlocking {
        knowAll()
        assertEquals(Outcome.Saved, store.lend("tide", true, 28, null))
        assertEquals(listOf("setLending tide true 28 ''", "myLending", "myBorrowing"), service.asked)
        assertEquals(28, yours("tide")?.remindDays)
        assertEquals(Outcome.Saved, store.lend("tide", true, null, "  Mind the spine "))
        assertEquals(null to "Mind the spine", yours("tide")!!.let { it.remindDays to it.note })
        assertEquals(Outcome.Saved, store.lend("tide", false, null, null))
        assertNull(yours("tide"))
        assertEquals("off while it's out", Outcome.Saved, store.lend("lantern", false, null, null))
        assertEquals(false to "l-lantern", yours("lantern")!!.let { it.on to it.loan?.id })
    }

    @Test fun `a no says why`() = runBlocking {
        knowAll()
        service.private += "tide"
        assertEquals(Outcome.Failed("A private book can't be lent. Turn off Private first."), store.lend("tide", true, 28, null))
        refuses("setLending", broken)
        assertEquals(again, store.lend("comet", false, null, null))
        refuses("setLending", offline)
        assertEquals(unreached, store.lend("comet", false, null, null))
        assertNotNull(yours("comet"))
        refuses("", offline)
        assertEquals("what was so before says nothing", unreached, store.lend("comet", true, 28, yours("comet")!!.note))
    }

    @Test fun `a lost answer is looked at, and what's so is done`() = runBlocking {
        knowAll()
        loses("setLending")
        assertEquals(Outcome.Saved, store.lend("tide", true, 14, "Mine"))
        assertEquals(Outcome.Saved, store.lend("tide", false, null, null))
        loses("setLending", also = "myLending")
        assertEquals("nobody knows", again, store.lend("tide", true, 14, null))
        service.before = { if (it.startsWith("setLending")) throw lost }
        service.after = {}
        store.load(force = true)
        assertEquals("other days", again, store.lend("tide", true, 28, null))
        assertEquals("another note", again, store.lend("tide", true, 14, "No"))
        assertEquals(Outcome.Saved, store.lend("tide", true, 14, " "))
    }

    @Test fun `it shows when it's saved though nothing can be asked after it`() = runBlocking {
        knowAll()
        service.before = { if (it.startsWith("my") || it.startsWith("friendsLending")) throw offline }
        assertEquals(Outcome.Saved, store.lend("comet", true, null, "New"))
        assertEquals(null to "New", yours("comet")!!.let { it.remindDays to it.note })
        assertEquals(Old.Offline, mine.old)
        assertEquals(Outcome.Saved, store.answer(yours("comet")!!.waiting.single(), true))
        assertEquals("r-ana" to emptyList<Any>(), yours("comet")!!.let { it.loan?.id to it.waiting })
        assertEquals(Outcome.Saved, store.askBack("r-ana", null))
        assertTrue(yours("comet")!!.let { it.loan!!.askedBack && it.kept })
        assertEquals(Outcome.Saved, store.back("r-ana"))
        assertNull(yours("comet")!!.loan)
        assertEquals(Outcome.Saved, store.ready("comet"))
        assertFalse(yours("comet")!!.kept)
        assertEquals(Outcome.Saved, store.lend("comet", false, null, null))
        assertNull(yours("comet"))
        assertEquals(Outcome.Saved, store.ask("ana-orchard", null))
        assertEquals("asked-ana-orchard" to 1, theirs("ana-orchard")!!.let { it.myRequest to it.place })
        assertEquals(listOf("l-pear", "r-salt", "asked-ana-orchard"), borrowed)
        assertEquals(Outcome.Saved, store.cancel("asked-ana-orchard"))
        assertEquals(null to null, theirs("ana-orchard")!!.let { it.myRequest to it.place })
        assertEquals(listOf("l-pear", "r-salt"), borrowed)
        assertEquals(Outcome.Saved, store.back("l-pear"))
        assertEquals(false to CopyState.Home, theirs("leo-pear")!!.let { it.withMe to it.state })
        assertEquals(listOf("r-salt"), borrowed)
        assertEquals("your library has one less", 1, refreshed)
    }

    // Who asked

    @Test fun `you lend it to who asked`() = runBlocking {
        knowAll()
        assertEquals(Outcome.Saved, store.answer(yours("comet")!!.waiting.single(), true))
        assertEquals("r-ana" to emptyList<Any>(), yours("comet")!!.let { it.loan?.id to it.waiting })
        assertNull(told.now.value)
    }

    @Test fun `not now can be taken back`() = runBlocking {
        knowAll()
        assertEquals(Outcome.Saved, store.answer(yours("comet")!!.waiting.single(), false))
        assertEquals(emptyList<Any>(), yours("comet")!!.waiting)
        assertEquals(Lending.SAID_NOT_NOW, told.now.value?.text)
        told.undo()
        assertEquals(listOf("undoNotNow r-ana"), asked("undo"))
        assertEquals(listOf("r-ana"), yours("comet")!!.waiting.map { it.id })
        assertNull(told.now.value)
    }

    @Test fun `taking back not now that fails says so`() = runBlocking {
        knowAll()
        store.answer(yours("comet")!!.waiting.single(), false)
        refuses("undoNotNow", broken)
        told.undo()
        assertEquals(again.words, told.now.value?.text)
        assertEquals(emptyList<Any>(), yours("comet")!!.waiting)
    }

    @Test fun `an answer that got lost isn't given twice`() = runBlocking {
        knowAll()
        loses("answerLoan")
        val request = yours("comet")!!.waiting.single()
        assertEquals(Outcome.Saved, store.answer(request, false))
        assertEquals("it can be taken back all the same", Lending.SAID_NOT_NOW, told.now.value?.text)
        told.undo()
        assertEquals(Outcome.Saved, store.answer(request, true))
        assertEquals(2, asked("answerLoan").size)
        assertEquals("r-ana", yours("comet")?.loan?.id)
    }

    @Test fun `who took their request back meanwhile isn't lent it, nor told`() = runBlocking {
        knowAll()
        val request = yours("comet")!!.waiting.single()
        service.lending = service.lending.map { it.copy(waiting = emptyList()) }
        assertEquals(Outcome.Failed("That request is no longer open."), store.answer(request, true))
        assertEquals("and it shows", emptyList<Any>(), yours("comet")!!.waiting)
        store.load(force = true)
        assertEquals(Outcome.Saved, store.answer(request, false))
        assertNull(told.now.value)
    }

    @Test fun `you ask for it back once, and say it's home`() = runBlocking {
        knowAll()
        loses("askForBack")
        assertEquals(Outcome.Saved, store.askBack("l-lantern", " No rush "))
        assertEquals(listOf("askForBack l-lantern 'No rush'"), asked("askForBack"))
        assertTrue(yours("lantern")!!.loan!!.askedBack)
        loses("returnLoan")
        assertEquals(Outcome.Saved, store.back("l-lantern"))
        assertEquals(null to true, yours("lantern")!!.let { it.loan to it.kept })
        loses("readyToLend")
        assertEquals(Outcome.Saved, store.ready("lantern"))
        assertFalse(yours("lantern")!!.kept)
    }

    @Test fun `it was said to be back a moment earlier`() = runBlocking {
        knowAll()
        service.lending = service.lending.map { it.copy(loan = null) }
        assertEquals(Outcome.Saved, store.back("l-lantern"))
        assertNull(yours("lantern")!!.loan)
        assertEquals(1, asked("returnLoan").size)
    }

    // Borrowing

    @Test fun `you ask for a copy, and take it back`() = runBlocking {
        knowAll()
        store.loadOffers(ORCHARD.id)
        assertEquals(Outcome.Saved, store.ask("ana-orchard", " After the holidays "))
        assertEquals(listOf("askToBorrow ana-orchard 'After the holidays'"), asked("askToBorrow"))
        assertEquals("asked-ana-orchard", theirs("ana-orchard")?.myRequest)
        assertEquals("on its book's page too", "asked-ana-orchard", store.offers.value[ORCHARD.id]?.copies?.single()?.myRequest)
        assertEquals(listOf("l-pear", "r-salt", "asked-ana-orchard"), borrowed)
        assertEquals(Outcome.Saved, store.cancel("asked-ana-orchard"))
        assertNull(theirs("ana-orchard")?.myRequest)
        assertNull(store.offers.value[ORCHARD.id]?.copies?.single()?.myRequest)
        assertEquals("it changes nothing in your library", 0, refreshed)
    }

    @Test fun `asking that got lost doesn't ask twice`() = runBlocking {
        knowAll()
        loses("askToBorrow")
        assertEquals(Outcome.Saved, store.ask("ana-orchard", null))
        assertEquals("asked-ana-orchard", theirs("ana-orchard")?.myRequest)
        loses("cancelLoan")
        assertEquals(Outcome.Saved, store.cancel("asked-ana-orchard"))
        refuses("askToBorrow", lost)
        assertEquals(again, store.ask("ana-orchard", null))
    }

    @Test fun `a copy that left the shelf says so, and goes`() = runBlocking {
        knowAll()
        service.friendsLend = service.friendsLend.filter { it.copyId != "ana-orchard" }
        assertEquals(Outcome.Failed("That book isn't on the lending shelf any more."), store.ask("ana-orchard", null))
        assertNull(theirs("ana-orchard"))
    }

    @Test fun `two more weeks, once`() = runBlocking {
        knowAll()
        loses("keepLonger")
        assertEquals(Outcome.Saved, store.longer("l-pear"))
        assertEquals("2027-01-16", mine.borrowing!!.first().dueOn)
        assertEquals("2027-01-16", theirs("leo-pear")!!.dueOn)
        service.after = {}
        assertEquals(Outcome.Failed("You can ask for more time in the last week, unless its owner needs it back."), store.longer("l-pear"))
        assertEquals("2027-01-16", mine.borrowing!!.first().dueOn)
    }

    @Test fun `you gave it back`() = runBlocking {
        knowAll()
        assertEquals(Outcome.Saved, store.back("l-pear"))
        assertEquals(listOf("r-salt"), borrowed)
        assertEquals(CopyState.Home to false, theirs("leo-pear")!!.let { it.state to it.withMe })
        assertEquals(1, refreshed)
    }

    @Test fun `one change at a time to each copy`() = runBlocking {
        knowAll()
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("setLending comet")) gate.await() }
        val request = yours("comet")!!.waiting.single()
        val first = async(start = CoroutineStart.UNDISPATCHED) { store.lend("comet", false, null, null) }
        assertEquals(Outcome.Busy, store.answer(request, true))
        assertEquals("another one isn't held up", Outcome.Saved, store.back("l-lantern"))
        gate.complete(Unit)
        assertEquals(Outcome.Saved, first.await())
        assertEquals(1, asked("setLending").size)
        assertEquals(emptyList<String>(), asked("answerLoan"))
    }
}
