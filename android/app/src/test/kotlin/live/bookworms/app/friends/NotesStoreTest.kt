package live.bookworms.app.friends

import java.time.Instant
import kotlinx.coroutines.CompletableDeferred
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
import live.bookworms.rules.NoteKind
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** What friends send each other with a book, as every page has it. */
class NotesStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withNotes()
    private var time: Instant = NOON
    private val moves = MutableSharedFlow<Unit>()
    private val told = Notes()
    private val friends by lazy { FriendStore(service, copiesIn(folder.root), ME, Notes()) { time } }
    private val store by lazy { NotesStore(service, friends, told, moves) { time } }
    private val known get() = store.forYou.value
    private fun book(id: String = "salt") = store.books.value[id]
    private fun sent() = book()?.notes?.sent?.map { it.id }

    private val lost = BackendError(504, "timeout", "")
    private val offline = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val ana get() = service.somebody("ana")
    private val leo get() = service.somebody("leo")

    private fun refuses(part: String, error: BackendError) { service.before = { if (it.startsWith(part)) throw error } }
    private fun loses(part: String) { service.after = { if (it.startsWith(part)) throw lost } }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private val sends get() = asked("sendFriendNote").map { it.split(" ")[1] }

    private suspend fun recommend(vararg to: String, words: String = "", arrived: (String) -> Unit = {}) = store.send("salt", to.toList(), NoteKind.Recommend, null, words, arrived)
    private suspend fun leave(vararg to: String, percent: Int = 45, words: String = "Wow.", arrived: (String) -> Unit = {}) = store.send("salt", to.toList(), NoteKind.Spot, percent, words, arrived)

    @Test fun `what's for you, and what there is about a book`() = runBlocking {
        assertEquals(KnownNotes(), known)
        assertNull(book())
        store.load()
        assertEquals(Triple(listOf("n-rec"), listOf("n-read"), listOf("n-wait")), known.forYou!!.let { all -> Triple(all.recommended.map { it.id }, all.reached.map { it.id }, all.waiting.map { it.id }) })
        store.loadBook("salt")
        assertEquals(Triple(listOf("n-read"), listOf("n-mine", "n-told"), listOf("n-wait")), book()!!.notes!!.let { all -> Triple(all.received.map { it.id }, all.sent.map { it.id }, all.waiting.map { it.id }) })
        assertNull("each book has its own", book("emma"))
    }

    @Test fun `what can't be asked isn't nothing, and what came stays`() = runBlocking {
        refuses("", broken)
        store.load()
        store.loadBook("salt")
        assertEquals(KnownNotes(null, Old.Failed) to KnownBookNotes(null, Old.Failed), known to book())
        service.before = {}
        store.load()
        store.loadBook("salt")
        assertEquals(listOf(null, null), listOf(known.old, book()!!.old))
        refuses("", offline)
        store.load(force = true)
        store.loadBook("salt")
        assertEquals(1 to Old.Offline, known.forYou!!.recommended.size to known.old)
        assertEquals(2 to Old.Offline, book()!!.notes!!.sent.size to book()!!.old)
    }

    @Test fun `what was just asked isn't asked again, unless it has to be`() = runBlocking {
        store.load()
        store.load()
        assertEquals(1, asked("notesForYou").size)
        time += FriendStore.GAP
        store.load()
        store.load(force = true)
        assertEquals(3, asked("notesForYou").size)
    }

    @Test fun `a note you got to in the last two weeks is for you, and an older one isn't`() = runBlocking {
        service.notesToYou = listOf(service.noteOf("new", "leo", NoteKind.Spot, "A", 1.0, reached = true, hoursAgo = 24 * 27), service.noteOf("old", "leo", NoteKind.Spot, "B", 1.0, reached = true, hoursAgo = 24 * 29))
        store.load()
        assertEquals(listOf("new"), known.forYou!!.reached.map { it.id })
    }

    @Test fun `once your books change, what may open is asked again`() = runBlocking {
        moves.emit(Unit)
        assertEquals("nothing was ever asked", emptyList<String>(), service.asked)
        store.load()
        store.loadBook("salt")
        store.loadBook("emma")
        service.asked.clear()
        service.notesAhead = emptyList()
        service.notesToYou += service.noteOf("n-wait", "ana", NoteKind.Spot, "There it is.", 62.5, reached = true, hoursAgo = 0)
        moves.emit(Unit)
        assertEquals("the note's words are there", listOf("There it is."), book()!!.notes!!.received.filter { it.id == "n-wait" }.map { it.body })
        assertEquals(emptyList<String>(), book()!!.notes!!.waiting.map { it.id } + known.forYou!!.waiting.map { it.id })
        assertEquals("Emma has none that could open", setOf("notesForYou", "bookNotes salt"), service.asked.toSet())
        service.notesToYou = emptyList()
        moves.emit(Unit)
        service.asked.clear()
        moves.emit(Unit)
        assertEquals("with none left nobody asks", emptyList<String>(), service.asked)
        store.load()
        assertEquals("but what's known may be old", 1, service.asked.size)
    }

    @Test fun `whoever you block is out of all of it at once`() = runBlocking {
        friends.load()
        store.load()
        store.loadBook("salt")
        store.loadBook("emma")
        // The database hasn't heard of it yet, as an answer that was on its way.
        val late = service.notesToYou to service.notesAhead
        friends.block(ana)
        assertEquals(emptyList<String>(), known.forYou!!.recommended.map { it.id } + known.forYou!!.waiting.map { it.id })
        assertEquals(listOf("n-read"), known.forYou!!.reached.map { it.id })
        assertEquals(listOf("n-read") to listOf("n-mine"), book()!!.notes!!.received.map { it.id } to sent())
        assertEquals(emptyList<String>(), book("emma")!!.notes!!.received.map { it.id })
        service.blockedIds = emptyList()
        service.notesToYou = late.first
        service.notesAhead = late.second
        store.load(force = true)
        assertEquals("nor by a late answer", emptyList<String>(), known.forYou!!.recommended.map { it.id })
    }

    // Sending

    @Test fun `goes to each friend once`() = runBlocking {
        store.loadBook("salt")
        val arrived = mutableListOf<String>()
        assertEquals(Outcome.Saved, leave("ana", "leo", words = "  Wow.  ", arrived = arrived::add))
        assertEquals(listOf("sendFriendNote ana salt Spot 45 'Wow.'", "sendFriendNote leo salt Spot 45 'Wow.'"), asked("sendFriendNote"))
        assertEquals(listOf("ana", "leo"), arrived)
        assertEquals("Note left for 2 friends. They'll see it when they get there.", told.now.value?.text)
        assertEquals("they're among yours", listOf("sent-4", "sent-3", "n-mine", "n-told"), sent())
    }

    @Test fun `a recommendation goes without a place, and its words may be none`() = runBlocking {
        service.notesByYou = emptyList()
        assertEquals(Outcome.Saved, store.send("emma", listOf("leo"), NoteKind.Recommend, 45, " "))
        assertEquals(listOf("sendFriendNote leo emma Recommend null ''"), asked("sendFriendNote"))
        assertEquals("Recommended to 1 friend.", told.now.value?.text)
        assertNull("nobody asked for that book's", book("emma"))
    }

    @Test fun `one who can't get it leaves the others`() = runBlocking {
        val arrived = mutableListOf<String>()
        assertEquals("You recommended it to Ana before", Outcome.Failed("Recommended to 1 friend. Some didn't go through: You've already recommended this book to them."), recommend("ana", "leo", arrived = arrived::add))
        assertEquals(listOf("leo"), arrived)
        assertNull("the sheet says it", told.now.value)
        assertEquals(Outcome.Failed("You can only send this to a friend."), leave("tom"))
    }

    @Test fun `what stops one that stops them all isn't tried again`() = runBlocking {
        for (error in listOf(offline to BookActions.OFFLINE, BackendError(400, "P0001", "", forReader = "You've sent a lot today. Try again tomorrow.") to "You've sent a lot today. Try again tomorrow.")) {
            service.asked.clear()
            refuses("sendFriendNote", error.first)
            assertEquals(Outcome.Failed(error.second), leave("ana", "leo"))
            assertEquals(listOf("ana"), sends)
        }
        service.asked.clear()
        refuses("sendFriendNote", broken)
        assertEquals(Outcome.Failed("That didn't go through. Try again."), leave("ana", "leo"))
        assertEquals(listOf("ana", "leo"), sends)
    }

    @Test fun `nothing goes before it's known what went before`() = runBlocking {
        refuses("sentNotes", broken)
        assertEquals(Outcome.Failed("That didn't go through. Try again."), leave("ana"))
        refuses("sentNotes", offline)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), leave("ana"))
        assertEquals(emptyList<String>(), sends)
    }

    @Test fun `one whose answer got lost is found`() = runBlocking {
        // The same words went to her at the same place before, so that one isn't it.
        service.notesByYou += service.noteOf("same", "ana", NoteKind.Spot, "Wow.", 45.0, mine = true)
        loses("sendFriendNote")
        assertEquals(Outcome.Saved, leave("ana", "leo"))
        assertEquals(listOf("ana", "leo"), sends)
        service.after = {}
        refuses("sendFriendNote", lost)
        assertEquals("it never got there", Outcome.Failed("That didn't go through. Try again."), leave("ana"))
    }

    @Test fun `nor does it go twice when nobody could say at first`() = runBlocking {
        service.after = { if (it.startsWith("sendFriendNote")) { service.before = { throw offline }; throw lost } }
        val arrived = mutableListOf<String>()
        assertEquals(Outcome.Failed("That didn't go through. Try again."), leave("ana", "leo", arrived = arrived::add))
        assertEquals(listOf("ana") to emptyList<String>(), sends to arrived)
        service.before = {}
        service.after = {}
        assertEquals(Outcome.Saved, leave("ana", "leo", arrived = arrived::add))
        assertEquals("Ana has hers", listOf("ana", "leo") to listOf("ana", "leo"), sends to arrived)
        assertEquals("Note left for 2 friends. They'll see it when they get there.", told.now.value?.text)
        assertEquals("the same once more is another one", Outcome.Saved, leave("ana"))
        assertEquals(listOf("ana", "leo", "ana"), sends)
    }

    @Test fun `two taps send it once`() = runBlocking {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("sendFriendNote")) gate.await() }
        val first = async { leave("leo") }
        while (sends.isEmpty()) kotlinx.coroutines.yield()
        assertEquals(Outcome.Busy, leave("leo"))
        gate.complete(Unit)
        assertEquals(Outcome.Saved, first.await())
        assertEquals(listOf("leo"), sends)
    }

    @Test fun `one that got there unheard isn't followed by a changed one without a word`() = runBlocking {
        service.after = { if (it.startsWith("sendFriendNote")) { service.before = { throw offline }; throw lost } }
        leave("ana")
        service.before = {}
        service.after = {}
        val arrived = mutableListOf<String>()
        assertEquals(
            Outcome.Failed("Note left for 1 friend. They'll see it when they get there. Some didn't go through: The note you tried before did get there. Send this one again to leave it too."),
            leave("ana", "leo", percent = 50, words = "Wow, really.", arrived = arrived::add),
        )
        assertEquals(listOf("ana", "leo") to listOf("leo"), sends to arrived)
        assertEquals("you meant it", Outcome.Saved, leave("ana", percent = 50, words = "Wow, really."))
        assertEquals(listOf("ana", "leo", "ana"), sends)
    }

    @Test fun `one that never got there is followed by the changed one`() = runBlocking {
        service.before = { if (it.startsWith("sendFriendNote")) { service.before = { throw offline }; throw lost } }
        leave("ana")
        service.before = {}
        assertEquals(Outcome.Saved, leave("ana", words = "Wow, really."))
        assertEquals(listOf("ana", "ana"), sends)
    }

    @Test fun `two books don't wait for each other`() = runBlocking {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("sendFriendNote leo salt")) gate.await() }
        val first = async { leave("leo") }
        while (sends.isEmpty()) kotlinx.coroutines.yield()
        assertEquals(Outcome.Saved, store.send("emma", listOf("leo"), NoteKind.Recommend, null, ""))
        gate.complete(Unit)
        assertEquals(Outcome.Saved, first.await())
    }

    @Test fun `to nobody is nothing`() = runBlocking {
        assertEquals(Outcome.Failed("Pick at least one friend."), leave())
        assertEquals(emptyList<String>(), service.asked)
    }

    // Taking away

    private fun everywhere() = known.forYou!!.run { recommended.map { it.id } + reached.map { it.id } } + store.books.value.values.flatMap { one -> one.notes!!.run { received + sent }.map { it.id } }

    private suspend fun all() {
        store.load()
        store.loadBook("salt")
        store.loadBook("emma")
    }

    @Test fun `is gone from every page, once it's gone`() = runBlocking {
        all()
        refuses("deleteFriendNote", broken)
        assertEquals(Outcome.Failed("Couldn't remove that. Try again."), store.remove("n-read"))
        refuses("deleteFriendNote", offline)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.remove("n-read"))
        assertEquals(2, everywhere().count { it == "n-read" })
        service.before = {}
        assertEquals(Outcome.Saved, store.remove("n-read"))
        assertEquals(Outcome.Saved, store.remove("n-mine"))
        assertEquals(listOf("n-rec", "n-told", "n-rec"), everywhere())
    }

    @Test fun `one that's gone already, or whose answer got lost, is gone`() = runBlocking {
        all()
        service.notesByYou = service.notesByYou.filter { it.id != "n-mine" }
        assertEquals(Outcome.Saved, store.remove("n-mine"))
        loses("deleteFriendNote")
        assertEquals("the second try finds none", Outcome.Saved, store.remove("n-told"))
        assertEquals(emptyList<String>(), sent())
    }

    @Test fun `puts a recommendation away`() = runBlocking {
        all()
        refuses("dismissRecommendation", broken)
        assertEquals(Outcome.Failed("Couldn't put that away. Try again."), store.dismiss("n-rec"))
        assertTrue("n-rec" in everywhere())
        service.before = {}
        var once = false
        service.after = { if (it.startsWith("dismissRecommendation") && !once) { once = true; throw lost } }
        assertEquals(Outcome.Saved, store.dismiss("n-rec"))
        assertTrue("n-rec" !in everywhere())
    }

    @Test fun `an answer that was on its way doesn't bring it back`() = runBlocking {
        all()
        val gate = CompletableDeferred<Unit>()
        service.after = { if (it == "notesForYou") gate.await() }
        val asking = async { store.load(force = true) }
        while (asked("notesForYou").size < 2) kotlinx.coroutines.yield()
        val removing = async { store.dismiss("n-rec") }
        while (asked("dismissRecommendation").isEmpty()) kotlinx.coroutines.yield()
        gate.complete(Unit)
        asking.await()
        assertEquals(Outcome.Saved, removing.await())
        assertEquals(emptyList<String>(), known.forYou!!.recommended.map { it.id })
    }

    @Test fun `reports one`() = runBlocking {
        assertEquals(Outcome.Saved, store.report("n-rec", ReportReason.Spam, " Ads. "))
        assertEquals(1, asked("reportFriendNote n-rec").size)
    }
}
