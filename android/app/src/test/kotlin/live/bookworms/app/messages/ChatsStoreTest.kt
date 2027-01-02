package live.bookworms.app.messages

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.before
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ChatKind
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.Conversation
import live.bookworms.rules.LoadedChat
import live.bookworms.rules.Person
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Your chats: the newest first, never fewer than you saw, and nobody you blocked. */
class ChatsStoreTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withChats().apply { itIs = NOON }
    private val chats get() = service.chats
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private var counted = 0
    private val offline = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")

    private fun store(people: FriendStore = friends) = main.kept(ChatsStore(service, people, copies, ME, notes) { counted++ })
    private fun opened(work: suspend (ChatsStore) -> Unit) = runBlocking {
        val store = store()
        store.load()
        service.asked.clear()
        work(store)
    }

    private val ChatsStore.now get() = shown.value
    private val ChatsStore.ids get() = now.chats?.map { it.id }
    private fun ChatsStore.chat(id: String) = now.chats!!.single { it.id == id }
    private fun asked(part: String = "chats") = service.asked.filter { it.startsWith(part) }
    private fun fails(part: String, error: BackendError = broken) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    /** So many more, each with somebody of its own and a minute older than the one before: old-1, old-2, … */
    private fun crowd(count: Int) {
        val more = (1..count).map { Conversation("old-$it", ChatKind.Friends, before(60L + it), friend = reader(it)) }
        chats.all += more
        chats.said += more.associate { it.id to listOf(ChatMessage("m-${it.id}", it.at, author = it.friend, body = "Hi")) }
    }

    private fun reader(n: Int) = Person("p$n", "p$n", "Reader $n")

    @Test fun `your chats, the newest first, with how much is new in each`() = opened { store ->
        assertEquals(listOf("chat-ana", "chat-tide"), store.ids)
        assertEquals(listOf(1, 2), store.now.chats!!.map { it.waits })
        assertFalse(store.now.more)
        assertNull(store.now.trouble)
        assertEquals("chat-ana", store.of("ana"))
        assertNull(store.of("leo"))
    }

    @Test fun `each time it's shown it's asked again`() = opened { store ->
        store.load()
        assertEquals(listOf("chats 30 null null"), asked())
    }

    @Test fun `nothing is known before the first answer`() = assertNull(store().now.chats)

    @Test fun `last time's list shows first, and stays when it can't be asked`() = runBlocking {
        store().load()
        fails("chats", offline)
        val next = store()
        next.load()
        assertEquals(listOf("chat-ana", "chat-tide"), next.ids)
        assertEquals(Old.Offline, next.now.trouble)
    }

    @Test fun `a list that couldn't be asked isn't an empty one`() = runBlocking {
        fails("chats")
        val store = store()
        store.load()
        assertNull(store.now.chats)
        assertEquals(Old.Failed, store.now.trouble)
        service.before = {}
        store.load()
        assertEquals(2, store.ids!!.size)
        assertNull(store.now.trouble)
    }

    @Test fun `that there was nothing last time isn't shown before it's asked`() = runBlocking {
        val before = chats.all
        chats.all = emptyList()
        store().load()
        chats.all = before
        fails("chats", offline)
        val next = store()
        next.load()
        assertNull(next.now.chats)
    }

    @Test fun `nothing shows before it's known whom you blocked`() = runBlocking {
        fails("friendships")
        val store = store()
        store.load()
        assertNull(store.now.chats)
        assertNotNull(store.now.trouble)
        assertNull(store.of("ana"))
    }

    // More of them

    @Test fun `older ones come when you ask, and a fresh look never takes them away`() {
        crowd(120)
        opened { store ->
            assertEquals(30, store.ids!!.size)
            assertTrue(store.now.more)
            val last = store.now.chats!!.last().at
            store.more()
            assertEquals(60, store.ids!!.size)
            assertEquals("no chat twice", 60, store.ids!!.toSet().size)
            store.load()
            assertEquals(listOf("chats 30 $last null", "chats 60 null null"), asked())
            assertEquals(60, store.ids!!.size)
            store.more()
            store.more()
            assertEquals(120, store.ids!!.size)
            service.asked.clear()
            store.load()
            assertEquals("the database gives a hundred at most", listOf("chats 100 null null"), asked())
            assertEquals(120, store.ids!!.size)
            assertTrue("two are left", store.now.more)
            store.more()
            assertEquals(122, store.ids!!.size)
            assertFalse(store.now.more)
        }
    }

    @Test fun `one that moved up from further down is there once`() {
        crowd(40)
        opened { store ->
            store.more()
            chats.says("old-40", "And now?", reader(40))
            store.load()
            assertEquals("old-40", store.ids!!.first())
            assertEquals(42, store.ids!!.size)
            assertEquals(42, store.ids!!.toSet().size)
        }
    }

    @Test fun `older ones that can't be asked are said so, and can be asked again`() {
        crowd(40)
        opened { store ->
            fails("chats")
            store.more()
            assertEquals("Couldn't load your messages. Try again.", notes.now.value?.text)
            assertEquals(30, store.ids!!.size)
            assertTrue(store.now.more)
            assertFalse(store.now.adding)
            assertNull("what's there isn't old", store.now.trouble)
            service.before = {}
            store.more()
            assertEquals(42, store.ids!!.size)
        }
    }

    @Test fun `asked for twice it's one question, and it says that it's on its way`() {
        crowd(40)
        opened { store ->
            val answer = CompletableDeferred<Unit>()
            service.before = { if (it.startsWith("chats")) answer.await() }
            main.launch { store.more() }
            main.launch { store.more() }
            assertTrue(store.now.adding)
            answer.complete(Unit)
            until { !store.now.adding }
            assertEquals(1, asked().size)
        }
    }

    // Looking for one

    @Test fun `what you look for is asked for once you stop, and the list stays until it's there`() = opened { store ->
        store.find("t")
        main.after(100)
        store.find("ti")
        main.after(249)
        assertEquals(emptyList<String>(), asked())
        assertEquals(listOf("chat-ana", "chat-tide"), store.ids)
        assertEquals("", store.now.words)
        main.after(1)
        until { store.now.words == "ti" }
        assertEquals(listOf("chats 30 null ti"), asked())
        assertEquals(listOf("chat-tide"), store.ids)
        store.find(" ")
        assertEquals("all of them at once", listOf("chat-ana", "chat-tide"), store.ids)
        assertEquals("", store.now.words)
        assertEquals(1, asked().size)
    }

    @Test fun `nobody found is known only once it was asked`() = opened { store ->
        store.find("zelda")
        assertEquals(2, store.ids!!.size)
        main.after(250)
        until { store.now.words == "zelda" }
        assertEquals(emptyList<String>(), store.ids)
        assertEquals("a chat is known also while you look for another", "chat-ana", store.of("ana"))
    }

    @Test fun `an older answer never lands on a newer question`() = opened { store ->
        val slow = CompletableDeferred<Unit>()
        service.before = { if (it == "chats 30 null ana") slow.await() }
        store.find("ana")
        main.after(250)
        store.find("tide")
        main.after(250)
        until { store.now.words == "tide" }
        slow.complete(Unit)
        settle()
        assertEquals(listOf("chat-tide"), store.ids)
    }

    @Test fun `what can't be looked for isn't answered with the whole list`() = opened { store ->
        fails("chats")
        store.find("tide")
        main.after(250)
        until { store.now.trouble != null }
        assertNull(store.now.chats)
        assertEquals("tide", store.now.words)
        service.before = {}
        store.load()
        assertEquals(listOf("chat-tide"), store.ids)
        store.find("")
        assertNull("that one was fine", store.now.trouble)
        assertEquals(2, store.ids!!.size)
    }

    @Test fun `only all of them are kept on the phone`() = opened { store ->
        store.find("tide")
        main.after(250)
        until { store.now.words == "tide" }
        settle()
        fails("chats", offline)
        val next = store()
        next.load()
        assertEquals(listOf("chat-ana", "chat-tide"), next.ids)
    }

    // What changes them

    @Test fun `read on its page it isn't new, and everybody who counts hears of it`() = opened { store ->
        val heard = mutableListOf<Conversation>()
        main.launch { store.changed.toList(heard) }
        store.told(store.chat("chat-tide").copy(unread = 0))
        assertEquals(0, store.chat("chat-tide").unread)
        assertEquals(1, store.chat("chat-ana").unread)
        assertEquals(1, counted)
        assertEquals(listOf("chat-tide"), heard.map { it.id })
        store.told(store.chat("chat-ana").copy(muted = true))
        assertTrue(store.chat("chat-ana").muted)
    }

    @Test fun `a list asked for before you read doesn't bring it back`() = opened { store ->
        val answer = CompletableDeferred<Unit>()
        service.after = { if (it.startsWith("chats")) answer.await() }
        main.launch { store.load() }
        until { asked().isNotEmpty() }
        store.told(store.chat("chat-ana").copy(unread = 0))
        answer.complete(Unit)
        settle()
        assertEquals(0, store.chat("chat-ana").unread)
        service.after = {}
        store.load()
        assertEquals("one from after that decides", 1, store.chat("chat-ana").unread)
    }

    @Test fun `while it shows it hears what's said`() = opened { store ->
        main.launch { store.watch() }
        until { chats.listening == 1 && asked().size == 1 }
        chats.says("chat-tide", "Who's in?", service.somebody("leo"))
        until { store.ids!!.first() == "chat-tide" }
        assertEquals("Who's in?", store.chat("chat-tide").last!!.body)
        until { counted == 1 }
    }

    // Whom you don't see

    @Test fun `somebody you block is off the list at once, and out of what's kept`() = opened { store ->
        keep("chat-ana")
        keep("chat-tide")
        val asking = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("block ")) asking.await() }
        main.launch { friends.block(service.somebody("ana")) }
        until { store.ids == listOf("chat-tide") }
        assertNotNull("it may still fail", kept("chat-ana"))
        asking.complete(Unit)
        until { runBlocking { kept("chat-ana") } == null }
        assertNotNull(kept("chat-tide"))
        assertNull(store.of("ana"))
        fails("", offline)
        val next = store(main.kept(FriendStore(service, copies, ME, notes) { NOON }))
        next.load()
        assertEquals(listOf("chat-tide"), next.ids)
    }

    @Test fun `somebody who couldn't be blocked is back, with what was kept`() = opened { store ->
        keep("chat-ana")
        fails("block ")
        assertTrue(friends.block(service.somebody("ana")) is Outcome.Failed)
        settle()
        assertEquals(listOf("chat-ana", "chat-tide"), store.ids)
        assertNotNull(kept("chat-ana"))
    }

    @Test fun `what's kept of a chat that isn't yours anymore goes`() = opened { store ->
        keep("chat-ana")
        keep("chat-tide")
        chats.all = chats.all.filter { it.id != "chat-tide" }
        store.load()
        until { runBlocking { kept("chat-tide") } == null }
        assertNotNull(kept("chat-ana"))
        assertEquals(listOf("chat-ana"), store.ids)
    }

    @Test fun `one where nothing has been said yet keeps what you couldn't send`() = opened { store ->
        val leo = Conversation("chat-leo", ChatKind.Friends, before(3L), friend = service.somebody("leo"))
        copies.write(ME, ChatModel.copyOf("chat-leo"), ChatCopy.serializer(), ChatCopy(leo, LoadedChat(emptyList(), null), listOf(Outgoing("c-1", "Hello?", problem = "Not sent. Try again."))))
        store.load()
        settle()
        assertNotNull(kept("chat-leo"))
    }

    @Test fun `one that's further down than the list goes stays kept`() {
        crowd(40)
        opened { store ->
            keep("old-40")
            store.load()
            settle()
            assertNotNull(kept("old-40"))
            // This one would be among those that came.
            keep("old-3")
            chats.all = chats.all.filter { it.id != "old-3" }
            store.load()
            until { runBlocking { kept("old-3") } == null }
            assertNotNull(kept("old-40"))
        }
    }

    private suspend fun keep(id: String) {
        val one = chats.all.single { it.id == id }
        copies.write(ME, ChatModel.copyOf(id), ChatCopy.serializer(), ChatCopy(one, LoadedChat(chats.said.getValue(id), null)))
    }

    private suspend fun kept(id: String) = copies.read(ME, ChatModel.copyOf(id), ChatCopy.serializer())

    private suspend fun settle() = repeat(20) {
        yield()
        Thread.sleep(5)
    }

    private suspend fun until(done: () -> Boolean) {
        repeat(400) {
            if (done()) return
            yield()
            Thread.sleep(5)
        }
        assertTrue("it didn't happen: ${service.asked}", done())
    }
}
