package live.bookworms.app.friends

import java.io.File
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Someone
import live.bookworms.app.data.copiesIn
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.usage.Counted
import live.bookworms.rules.Person
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Where you and others stand, and all that changes it. */
class FriendStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withPeople()
    private val copies by lazy { copiesIn(File(folder.root, "copies")) }
    private val notes = Notes()
    private val counts = Counted()
    private var clock = NOON
    private fun store(userId: String = ME) = main.kept(FriendStore(service, copies, userId, notes, counts) { clock })

    private val lost = BackendError(null, "offline", "")
    private val broken = BackendError(500, "", "")

    private fun opened(work: suspend CoroutineScope.(FriendStore) -> Unit) = runBlocking {
        val store = store().apply { load() }
        until { store.lists.value?.at(NOON)?.statuses?.size == 2 }
        service.asked.clear()
        work(store)
    }

    private suspend fun until(what: () -> Boolean) = withTimeout(2_000) { while (!what()) delay(5) }
    private fun person(id: String): Person = service.people.first { it.person.id == id }.person
    private fun FriendStore.names(of: FriendLists.() -> List<Person>) = lists.value!!.of().map { it.id }
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }
    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw lost }
    }

    // Loading

    @Test fun `everybody stands where they are, who reads now first`() = opened { store ->
        val now = store.lists.value!!.at(NOON)
        assertEquals(listOf("leo", "ana"), now.friends.map { it.id })
        assertEquals("Emma", now.statuses.getValue("leo").reading?.book?.title)
        assertEquals(62.5, now.statuses.getValue("ana").latest?.percent)
        assertEquals(listOf(listOf("ines"), listOf("tom"), listOf("zed")), listOf(store.names { incoming }, store.names { outgoing }, store.names { blocked }))
        assertEquals(
            listOf(Standing.Friend("f-ana"), Standing.AsksYou("f-ines"), Standing.Asked("f-tom"), Standing.Blocked, Standing.None),
            listOf("ana", "ines", "tom", "zed", "priya").map(store::standing),
        )
        assertNull(store.trouble.value)
    }

    @Test fun `nothing is known before the first answer`() {
        assertEquals(Standing.Unknown, store().standing("ana"))
    }

    @Test fun `somebody stops reading five minutes after they were last heard of`() = opened { store ->
        assertEquals("leo", store.lists.value!!.at(NOON.plusSeconds(4 * 60)).friends.first().id)
        val later = store.lists.value!!.at(NOON.plusSeconds(4 * 60 + 1))
        assertNull(later.statuses["leo"]?.reading)
        assertEquals("ana", later.friends.first().id)
    }

    @Test fun `last time's friends show first, but nobody reads now by an old copy`() = runBlocking {
        store().load()
        until { service.asked.contains("lastActive") }
        delay(20)
        val answer = CompletableDeferred<Unit>()
        service.friendIds = listOf("ana")
        service.before = { if (it == "friendships") answer.await() }
        val store = store()
        val loading = async { store.load() }
        until { store.lists.value != null }
        assertEquals(listOf("ana", "leo"), store.lists.value!!.at(NOON).friends.map { it.id })
        assertTrue(store.lists.value!!.at(NOON).statuses.values.none { it.reading != null })
        answer.complete(Unit)
        loading.await()
        assertEquals(listOf("ana"), store.names { friends })
    }

    @Test fun `without a connection the last copy says it may be old, and with nothing there's nothing`() = runBlocking {
        fails("", lost)
        val first = store().apply { load() }
        assertNull(first.lists.value)
        assertEquals(Old.Offline, first.trouble.value)
        service.before = {}
        first.load()
        assertNull(first.trouble.value)
        fails("", broken)
        val second = store().apply { load() }
        assertEquals(listOf("ana", "leo"), second.names { friends })
        assertEquals(Old.Failed, second.trouble.value)
    }

    @Test fun `what comes beside the friends may fail alone and stays as it was`() = opened { store ->
        service.before = { if (it != "friendships") throw broken }
        service.friendIds = listOf("ana")
        store.load(force = true)
        assertEquals(listOf("ana"), store.names { friends })
        assertEquals(listOf("zed"), store.names { blocked })
        assertNull(store.trouble.value)
    }

    @Test fun `it asks again after ten seconds, or when you ask for it`() = opened { store ->
        store.load()
        assertTrue(service.asked.isEmpty())
        store.load(force = true)
        assertEquals(1, service.asked.count { it == "friendships" })
        clock = clock.plusSeconds(10)
        store.load()
        assertEquals(2, service.asked.count { it == "friendships" })
    }

    @Test fun `another account never sees them`() = opened {
        fails("", lost)
        assertNull(store("another").apply { load() }.lists.value)
    }

    // Tapping

    @Test fun `a request you accept shows at once and stays`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("acceptFriend")) answer.await() }
        val saving = async { store.accept(person("ines")) }
        until { store.standing("ines") is Standing.Friend }
        assertEquals(emptyList<String>(), store.names { incoming })
        assertEquals(Outcome.Busy, store.accept(person("ines")))
        answer.complete(Unit)
        assertEquals(Outcome.Saved, saving.await())
        assertEquals(Standing.Friend("f-ines"), store.standing("ines"))
        assertEquals(1, service.asked.count { it.startsWith("acceptFriend") })
    }

    @Test fun `a tap that fails is taken back and says so`() = opened { store ->
        fails("acceptFriend", broken)
        assertEquals(Outcome.Failed(BookActions.DIDNT_SAVE), store.accept(person("ines")))
        assertEquals(Standing.AsksYou("f-ines"), store.standing("ines"))
        fails("", lost)
        assertEquals(Outcome.Failed(BookActions.OFFLINE), store.end(person("ana")))
        assertEquals(Standing.Friend("f-ana"), store.standing("ana"))
    }

    @Test fun `when the answer got lost, what's so decides`() = opened { store ->
        loses("acceptFriend")
        assertEquals(Outcome.Saved, store.accept(person("ines")))
        loses("addFriend")
        assertEquals(Outcome.Saved, store.add(person("priya")))
        assertEquals(Standing.Asked("f-priya"), store.standing("priya"))
        loses("block")
        assertEquals(Outcome.Saved, store.block(person("ana")))
        loses("endFriendship")
        assertEquals(Outcome.Saved, store.end(person("leo")))
        loses("unblock")
        assertEquals(Outcome.Saved, store.unblock(person("zed")))
        service.after = {}
        fails("endFriendship", lost)
        assertEquals("it never got there", Outcome.Failed(BookActions.OFFLINE), store.end(person("ines")))
    }

    @Test fun `a request they took back isn't there anymore, and nobody says why`() = opened { store ->
        service.askedYou = emptyList()
        assertEquals(Outcome.Failed("That request isn't there anymore."), store.accept(person("ines")))
        assertEquals(Standing.None, store.standing("ines"))
        assertTrue(store.names { incoming }.isEmpty())
    }

    @Test fun `accepting again what was accepted already is no failure`() = opened { store ->
        loses("acceptFriend")
        service.before = { if (it == "friendships") throw lost }
        assertEquals("nobody can tell yet", Outcome.Failed(BookActions.OFFLINE), store.accept(person("ines")))
        assertEquals(Standing.AsksYou("f-ines"), store.standing("ines"))
        service.before = {}
        assertEquals(Outcome.Saved, store.accept(person("ines")))
        assertEquals(Standing.Friend("f-ines"), store.standing("ines"))
    }

    @Test fun `a block waits for what's still being saved of them, also when its page is gone`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("acceptFriend")) answer.await() }
        val accepting = async { store.accept(person("ines")) }
        until { store.standing("ines") is Standing.Friend }
        val page = launch { store.block(person("ines")) }
        delay(20)
        assertTrue(service.asked.none { it.startsWith("block ") })
        page.cancel()
        answer.complete(Unit)
        assertEquals(Outcome.Saved, accepting.await())
        until { store.names { blocked }.contains("ines") && "ines" in service.blockedIds }
        assertTrue("ines" !in service.friendIds)
    }

    @Test fun `whoever you blocked is gone from the phone's copy too, when the lists can't be asked again`() = opened { store ->
        service.before = { if (it == "friendships") throw lost }
        assertEquals(Outcome.Saved, store.block(person("ana")))
        delay(50)
        val next = store().apply { load() }
        assertEquals(Old.Offline, next.trouble.value)
        assertEquals(listOf("leo"), next.names { friends })
        assertEquals(Standing.Blocked, next.standing("ana"))
    }

    @Test fun `no copy of their page stays when the answer to a block got lost`() = opened { store ->
        copies.write(ME, FriendStore.pageOf("ana_reads"), Someone.serializer(), service.people.first())
        loses("block")
        assertEquals(Outcome.Saved, store.block(person("ana")))
        assertNull(copies.read(ME, FriendStore.pageOf("ana_reads"), Someone.serializer()))
    }

    @Test fun `two quick taps don't undo each other`() = opened { store ->
        service.askedYou = listOf("ines", "priya")
        store.load(force = true)
        val slow = CompletableDeferred<Unit>()
        service.before = {
            if (it == "acceptFriend f-ines") {
                slow.await()
                throw broken
            }
        }
        val first = async { store.accept(person("ines")) }
        until { store.standing("ines") is Standing.Friend }
        assertEquals(Outcome.Saved, store.end(person("priya")))
        assertTrue(store.standing("ines") is Standing.Friend)
        assertEquals(Standing.None, store.standing("priya"))
        slow.complete(Unit)
        first.await()
        assertEquals(listOf("ines"), store.names { incoming })
        assertEquals(Standing.None, store.standing("priya"))
    }

    @Test fun `it stays saved when the lists can't be asked again`() = opened { store ->
        service.before = { if (it == "friendships") throw lost }
        assertEquals(Outcome.Saved, store.accept(person("ines")))
        assertEquals(Outcome.Saved, store.add(person("priya")))
        assertTrue(store.standing("ines") is Standing.Friend)
        assertEquals(Standing.Asked(null), store.standing("priya"))
        assertEquals("nobody knows yet what to take back", Outcome.Failed(BookActions.OFFLINE), store.end(person("priya")))
        service.before = {}
        assertEquals(Outcome.Saved, store.end(person("priya")))
        assertEquals("endFriendship f-priya", service.asked.last { it.startsWith("endFriendship") })
    }

    @Test fun `you ask somebody, and it counts once, when they took it`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addFriend")) answer.await() }
        val asking = async { store.add(person("priya")) }
        until { store.standing("priya") == Standing.Asked(null) }
        assertTrue(counts.signals.isEmpty())
        answer.complete(Unit)
        assertEquals(Outcome.Saved, asking.await())
        assertEquals(Standing.Asked("f-priya"), store.standing("priya"))
        assertEquals(listOf("Friend.requested"), counts.signals)
        service.before = {}
        assertEquals(Outcome.Saved, store.end(person("priya")))
        assertEquals(Standing.None, store.standing("priya"))
        assertEquals(1, counts.signals.size)
    }

    @Test fun `what isn't asked yet is taken back once it is`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("addFriend")) answer.await() }
        val asking = async { store.add(person("priya")) }
        until { store.standing("priya") == Standing.Asked(null) }
        val ending = async { store.end(person("priya")) }
        delay(20)
        answer.complete(Unit)
        assertEquals(listOf(Outcome.Saved, Outcome.Saved), listOf(asking.await(), ending.await()))
        assertEquals("endFriendship f-priya", service.asked.last { it.startsWith("endFriendship") })
        assertEquals(Standing.None, store.standing("priya"))
    }

    @Test fun `asking somebody who just asked you makes you friends, and isn't a request`() = opened { store ->
        service.askedYou = listOf("ines", "priya")
        assertEquals(Outcome.Saved, store.add(person("priya")))
        assertEquals(Standing.Friend("f-priya"), store.standing("priya"))
        assertTrue(counts.signals.isEmpty())
    }

    @Test fun `somebody who takes no requests`() = opened { store ->
        assertEquals(Outcome.Failed("Quiet isn't taking friend requests right now."), store.add(person("quiet")))
        assertEquals(Standing.None, store.standing("quiet"))
    }

    @Test fun `blocking takes them from everywhere at once, and unblocking brings no friendship back`() = opened { store ->
        copies.write(ME, FriendStore.pageOf("ana_reads"), Someone.serializer(), service.people.first())
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("block")) answer.await() }
        val blocking = async { store.block(person("ana")) }
        until { store.standing("ana") == Standing.Blocked }
        assertEquals(listOf("leo"), store.lists.value!!.at(NOON).friends.map { it.id })
        assertEquals(listOf("ana", "zed"), store.names { blocked })
        answer.complete(Unit)
        assertEquals(Outcome.Saved, blocking.await())
        assertNull("no copy of their page stays", copies.read(ME, FriendStore.pageOf("ana_reads"), Someone.serializer()))
        assertEquals(Outcome.Saved, store.unblock(person("ana")))
        assertEquals(Standing.None, store.standing("ana"))
    }

    @Test fun `a tap goes on when its page is gone, and a note tells what went wrong`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("endFriendship")) {
                answer.await()
                throw broken
            }
        }
        val page = launch { store.end(person("ana")) }
        until { store.standing("ana") == Standing.None }
        page.cancel()
        answer.complete(Unit)
        until { notes.now.value != null }
        assertEquals(BookActions.DIDNT_SAVE, notes.now.value?.text)
        assertEquals(Standing.Friend("f-ana"), store.standing("ana"))
    }

    @Test fun `you say you're here once in five minutes, and again when it wasn't heard`() = runBlocking {
        fun said() = service.asked.count { it == "active" }
        val store = store()
        service.before = { if (it == "active") throw lost }
        store.here()
        service.before = {}
        store.here()
        assertEquals(2, said())
        clock = NOON.plusSeconds(299)
        store.here()
        assertEquals(2, said())
        clock = NOON.plusSeconds(300)
        store.here()
        assertEquals(3, said())
    }
}
