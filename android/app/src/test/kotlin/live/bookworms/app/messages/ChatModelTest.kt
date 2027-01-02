package live.bookworms.app.messages

import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.MainNow
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.copiesIn
import live.bookworms.app.friends.FriendStore
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.before
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.Notes
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatReaction
import live.bookworms.rules.ChatReply
import live.bookworms.rules.ChatState
import live.bookworms.rules.ChatWriting
import live.bookworms.rules.ReportReason
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** One chat: each message goes out once and in order, and what couldn't is never lost. */
class ChatModelTest {
    @get:Rule val main = MainNow()
    @get:Rule val folder = TemporaryFolder()

    private val service = FakeBackend().withChats().apply { itIs = NOON }
    private val chats get() = service.chats
    private val notes = Notes()
    private val copies by lazy { copiesIn(folder.root) }
    private val friends by lazy { main.kept(FriendStore(service, copies, ME, notes) { NOON }) }
    private var told = 0
    private val offline = BackendError(null, "offline", "")
    private val broken = BackendError(500, "XX000", "no")
    private val slow = BackendError(504, "timeout", "")
    private val no = BackendError(403, "42501", "not your conversation")

    private fun model(id: String = "chat-ana", people: FriendStore = friends) = main.kept(ChatModel(service, copies, ME, people, notes, id) { told++ })

    private fun opened(id: String = "chat-ana", work: suspend (ChatModel) -> Unit) = runBlocking {
        val model = model(id)
        model.load()
        service.asked.clear()
        work(model)
    }

    private val ChatModel.now get() = state.value
    private val ChatModel.words get() = now.said!!.messages.map { it.body }
    private val ChatModel.waiting get() = now.going.map { it.body to it.problem }
    private fun ChatModel.says(words: String): Boolean {
        draft.setTextAndPlaceCursorAtEnd(words)
        return send()
    }

    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    private fun fails(part: String, error: BackendError) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    private fun loses(part: String) {
        service.after = { if (it.startsWith(part)) throw slow }
    }

    private fun many(from: Int, count: Int) = List(count) { ChatMessage("n-${1_000 + from + it}", NOON.plusSeconds(from + it.toLong()).toString(), author = service.somebody("ana"), body = "${from + it}") }

    // Reading

    @Test fun `opens with the newest, the oldest first`() = runBlocking {
        val model = model()
        model.load()
        assertEquals("Ana Reyes", model.now.conversation!!.name)
        assertEquals(listOf("Did you start it?", "Last night. The harbor scene!", "Coffee on Thursday?", "Yes, at the usual place"), model.words)
        assertEquals(Older.None, model.now.older)
        assertNull(model.now.trouble)
    }

    @Test fun `offline it's what this phone last saw, and says so`() = runBlocking {
        model().load()
        service.before = { throw offline }
        val again = model()
        assertEquals("it shows before anything was asked", 4, again.now.said!!.messages.size)
        again.load()
        assertEquals(Old.Offline, again.now.trouble)
        assertEquals("Ana Reyes", again.now.conversation!!.name)
        service.before = {}
        again.load()
        assertNull(again.now.trouble)
    }

    @Test fun `never asked and no way to ask`() = runBlocking {
        fails("chat", broken)
        fails("messages", broken)
        val model = model()
        model.load()
        assertNull(model.now.said)
        assertEquals(Old.Failed, model.now.trouble)
    }

    @Test fun `while nobody can say whom you blocked it says it couldn't load, and not that it's loading`() = runBlocking {
        fails("friendships", broken)
        val model = model()
        model.load()
        assertNull("nobody's words show", model.now.said)
        assertEquals(Old.Failed, model.now.trouble)
        fails("friendships", offline)
        model.load()
        assertEquals(Old.Offline, model.now.trouble)
        service.before = {}
        model.load()
        assertEquals(4, model.words.size)
        assertNull(model.now.trouble)
    }

    @Test fun `what was taken back since isn't in the chat again`() = runBlocking {
        chats.page = 3
        model().load()
        chats.said += "chat-ana" to chats.said.getValue("chat-ana").filter { it.id != "a-2" } + many(0, 2)
        val again = model()
        assertTrue(again.words.toString(), "Last night. The harbor scene!" in again.words)
        again.load()
        assertEquals("the copy is no part of what the database says now", listOf("Yes, at the usual place", "0", "1"), again.words)
    }

    @Test fun `not open to you, or not anymore`() = runBlocking {
        val model = model()
        model.load()
        chats.all = chats.all.filter { it.id != "chat-ana" }
        model.load()
        assertTrue(model.now.gone)
        assertNull(model.now.said)
        assertNull("nothing of it stays on the phone", copies.read(ME, ChatModel.copyOf("chat-ana"), ChatCopy.serializer()))
        assertTrue(model("nowhere").also { it.load() }.now.gone)
    }

    @Test fun `earlier ones join without a double`() = runBlocking {
        chats.page = 3
        val model = model()
        model.load()
        assertEquals(Older.More, model.now.older)
        model.earlier()
        assertEquals(4, model.words.size)
        assertEquals(Older.None, model.now.older)
        service.asked.clear()
        model.earlier()
        assertEquals("there's nothing before the first", emptyList<String>(), service.asked)
    }

    @Test fun `earlier ones that can't be had wait for your tap`() = runBlocking {
        chats.page = 3
        val model = model()
        model.load()
        fails("messages chat-ana a-2", broken)
        model.earlier()
        assertEquals(Older.Failed, model.now.older)
        assertEquals("Couldn't load earlier messages. Try again.", notes.now.value!!.text)
        service.before = {}
        model.earlier()
        assertEquals(Older.None, model.now.older)
    }

    @Test fun `more came in than a page holds, so it starts over without a hole`() = runBlocking {
        chats.page = 3
        val model = model()
        model.load()
        model.earlier()
        many(0, 5).forEach { chats.put("chat-ana", it) }
        model.load()
        assertEquals(listOf("2", "3", "4"), model.words)
        assertEquals(Older.More, model.now.older)
        model.earlier()
        assertEquals(listOf("Yes, at the usual place", "0", "1", "2", "3", "4"), model.words)
    }

    @Test fun `news asks for this chat, and another's asks for nothing`() = opened { model ->
        main.launch { model.watch() }
        service.asked.clear()
        chats.says("chat-ana", "Which Thursday?")
        assertEquals(listOf("messages chat-ana null"), service.asked)
        assertEquals("Which Thursday?", model.words.last())
        service.asked.clear()
        chats.news.emit("chat-tide")
        assertEquals(emptyList<String>(), service.asked)
        chats.news.emit(null)
        assertEquals(setOf("chat chat-ana", "messages chat-ana null"), service.asked.toSet())
    }

    @Test fun `news while it's being asked asks once more`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        var first = true
        service.after = { if (it.startsWith("messages") && first) { first = false; held.await() } }
        main.launch { model.load() }
        repeat(3) { main.launch { model.heard("chat-ana") } }
        assertEquals(1, asked("messages").size)
        held.complete(Unit)
        assertEquals(2, asked("messages").size)
    }

    @Test fun `who you block is gone at once, here and from the copy`() = opened("chat-tide") { model ->
        friends.block(service.somebody("leo"))
        assertEquals(listOf("t-2", "t-3"), model.now.said!!.messages.map { it.id })
        assertEquals(listOf("t-2", "t-3"), copies.read(ME, ChatModel.copyOf("chat-tide"), ChatCopy.serializer())!!.said.messages.map { it.id })
    }

    @Test fun `what others quote of whoever you block goes too, and so does your answer to them`() = opened("chat-tide") { model ->
        val leo = service.somebody("leo")
        chats.put("chat-tide", ChatMessage("t-5", before(20), author = service.somebody("ana"), body = "Thanks!", reply = ChatReply("t-4", ChatState.Open, leo.displayName, "I will, like last time")))
        chats.put("chat-tide", ChatMessage("t-6", before(10), author = service.somebody("ana"), body = "You said so", reply = ChatReply("long-ago", ChatState.Open, leo.displayName, "Always me")))
        chats.put("chat-tide", ChatMessage("t-7", before(5), author = service.somebody("ana"), body = "I have some", reply = ChatReply("t-2", ChatState.Open, "Sam Okafor", "Who is bringing the biscuits?")))
        model.load()
        val last = model.now.said!!.messages.single { it.id == "t-4" }
        fails("send", broken)
        model.replyTo = last
        model.says("Great")
        assertEquals("t-4", model.now.going.single().replyTo?.id)
        model.replyTo = last
        friends.block(leo)
        assertNull(model.now.going.single().replyTo)
        val quotes = listOf(null, null, "Who is bringing the biscuits?")
        assertEquals(quotes, model.now.said!!.messages.takeLast(3).map { it.reply?.body })
        assertEquals(quotes, copies.read(ME, ChatModel.copyOf("chat-tide"), ChatCopy.serializer())!!.said.messages.takeLast(3).map { it.reply?.body })
        assertNull(model.replyTo)
    }

    @Test fun `an answer that was on its way when you blocked them doesn't open the chat again`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.after = { if (it.startsWith("messages")) held.await() }
        main.launch { model.heard("chat-ana") }
        assertEquals(1, asked("messages").size)
        assertEquals(Outcome.Saved, model.block())
        val seen = mutableListOf<Boolean>()
        main.launch { model.state.collect { seen += it.gone } }
        held.complete(Unit)
        assertEquals("closed, and never anything else", setOf(true), seen.toSet())
        assertNull(model.now.said)
        assertNull(copies.read(ME, ChatModel.copyOf("chat-ana"), ChatCopy.serializer()))
    }

    @Test fun `a chat with whoever you block closes, and nothing more goes out`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("send")) held.await() }
        model.says("one")
        model.says("two")
        assertEquals(Outcome.Saved, model.block())
        assertTrue(model.now.gone)
        assertEquals(emptyList<Outgoing>(), model.now.going)
        held.complete(Unit)
        assertEquals("the second never left", 1, asked("send").size)
        assertNull(copies.read(ME, ChatModel.copyOf("chat-ana"), ChatCopy.serializer()))
    }

    @Test fun `a block that fails gives the chat back, and sends nothing by itself`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("send")) held.await()
            if (it.startsWith("block ")) throw broken
        }
        model.says("one")
        model.says("two")
        assertEquals(Outcome.Failed("That didn't save. Try again."), model.block())
        assertFalse(model.now.gone)
        assertEquals("a-4", model.now.said!!.messages.last().id)
        assertEquals(listOf("one" to "Not sent. Try again.", "two" to "Not sent. Try again."), model.now.going.map { it.body to it.problem })
        assertEquals(2, copies.read(ME, ChatModel.copyOf("chat-ana"), ChatCopy.serializer())!!.going.size)
        held.complete(Unit)
        assertEquals("the first had left already", listOf("two"), model.now.going.map { it.body })
        model.again(model.now.going.single())
        assertEquals(listOf("one", "two"), chats.said.getValue("chat-ana").takeLast(2).map { it.body })
        assertEquals(2, asked("send").size)
    }

    @Test fun `seen once for each new one`() = opened { model ->
        model.read()
        model.read()
        assertEquals(listOf("read chat-ana"), asked("read"))
        assertEquals(1, told)
        chats.says("chat-ana", "Which Thursday?")
        model.load()
        fails("read", broken)
        model.read()
        service.before = {}
        model.read()
        assertEquals("one that wasn't saved is told again", 3, asked("read").size)
        assertEquals(2, told)
    }

    @Test fun `a book somebody shared comes with the message, and one you can't read is asked for once`() = runBlocking {
        val gone = "5a170000-0000-4000-8000-00000000dead"
        chats.put("chat-ana", ChatMessage("l-1", before(2), author = service.somebody("ana"), body = "https://bookworms.live/books/$KITE_ID"))
        chats.put("chat-ana", ChatMessage("l-2", before(1), author = service.somebody("ana"), body = "https://bookworms.live/books/$gone"))
        val model = model()
        model.load()
        assertEquals(mapOf(KITE_ID to KITE_BOOK, gone to null), model.now.cards)
        model.load()
        assertEquals(1, asked("chatBooks").size)
    }

    // Writing

    @Test fun `it shows at once, and goes under one id`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("send")) held.await() }
        model.about = model.now.conversation!!.books.first()
        model.replyTo = model.now.said!!.messages.last()
        assertTrue(model.says("  At ten?  "))
        assertEquals(listOf("At ten?" to null), model.waiting)
        val going = model.now.going.single()
        assertEquals("a-4" to SALT_BOOK, going.replyTo!!.id to going.book)
        assertEquals("", model.draft.text.toString())
        assertNull(model.replyTo)
        assertEquals("the book stays picked for the next", SALT_ID, model.about!!.id)
        held.complete(Unit)
        assertEquals(listOf("send chat-ana ${going.clientId} [At ten?] a-4 $SALT_ID"), asked("send"))
        assertEquals(emptyList<Outgoing>(), model.now.going)
        assertEquals("its row stays the same one", going.clientId, model.now.said!!.messages.last().key)
    }

    @Test fun `what another page of this chat remembers doesn't come back once it's sent`() = opened { model ->
        model.draft.setTextAndPlaceCursorAtEnd("Half a thought")
        val left = model.kept()
        assertTrue(model.says("Half a thought, and the rest"))
        model.back(left)
        assertEquals("", model.draft.text.toString())
        val fresh = model()
        fresh.back(left)
        assertEquals("after Android closed the app it does", "Half a thought", fresh.draft.text.toString())
    }

    @Test fun `nothing, and too much, isn't sent`() = opened { model ->
        assertFalse(model.says("   "))
        assertFalse(model.says("a".repeat(2_001)))
        assertEquals("what you wrote stays", 2_001, model.draft.text.length)
        assertTrue("a letter of two halves is one", model.says("😀".repeat(2_000)))
        assertEquals(1, asked("send").size)
    }

    @Test fun `several go one after the other, as they were written`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("send") && "[one]" in it) held.await() }
        listOf("one", "two", "three").forEach { model.says(it) }
        assertEquals(1, asked("send").size)
        assertEquals(3, model.now.going.size)
        held.complete(Unit)
        assertEquals(listOf("one", "two", "three"), model.words.takeLast(3))
        assertEquals(emptyList<Outgoing>(), model.now.going)
    }

    @Test fun `one that's refused stays with its words, and those after it go on`() = opened { model ->
        service.before = { if ("[one]" in it) throw BackendError(400, "54000", "slow down") }
        model.says("one")
        model.says("two")
        assertEquals(listOf("one" to "That's a lot of messages at once. Wait a moment, then try again."), model.waiting)
        assertEquals("two", model.words.last())
        service.before = {}
        val again = model.now.going.single()
        model.again(again)
        assertEquals(listOf("two", "one"), model.words.takeLast(2))
        assertEquals("under the same id", 2, asked("send chat-ana ${again.clientId} ").size)
    }

    @Test fun `a lost answer never makes two of it`() = opened { model ->
        loses("send")
        model.says("one")
        service.after = {}
        assertEquals("one", model.words.last())
        assertEquals(5, model.words.size)
        assertEquals(emptyList<Outgoing>(), model.now.going)
        assertEquals(1, asked("send").toSet().size)
    }

    @Test fun `offline it waits for you, also when the app was closed`() = opened { model ->
        service.before = { throw offline }
        model.says("one")
        assertEquals(listOf("one" to "Not sent. You're not connected."), model.waiting)
        val again = model()
        assertEquals(listOf("one" to "Not sent. You're not connected."), again.waiting)
        assertEquals(model.now.going.single().clientId, again.now.going.single().clientId)
        service.before = {}
        again.again(again.now.going.single())
        assertEquals("one", again.words.last())
        assertEquals("nothing is left of it", emptyList<Outgoing>(), model().now.going)
    }

    @Test fun `closed while it was going, it says so, or finds that it went`() = opened { model ->
        val never = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("send")) never.await() }
        model.says("one")
        val id = model.now.going.single().clientId
        service.before = {}
        val again = model()
        assertEquals(listOf("one" to "Not sent. Try again."), again.waiting)
        chats.put("chat-ana", ChatMessage("m-9", "$NOON", author = service.somebody("ana").copy(id = ME), body = "one", clientId = id))
        again.load()
        assertEquals(emptyList<Outgoing>(), again.now.going)
    }

    @Test fun `you can take back what wasn't sent`() = opened { model ->
        fails("send", broken)
        model.says("one")
        assertEquals(listOf("one" to "Not sent. Try again."), model.waiting)
        model.drop(model.now.going.single())
        assertEquals(emptyList<Outgoing>(), model.now.going)
        assertEquals(emptyList<Outgoing>(), model().now.going)
    }

    @Test fun `you can't write there anymore`() = opened { model ->
        chats.all = chats.all.map { it.copy(writing = ChatWriting.NotFriends) }
        model.says("one")
        assertEquals(listOf("one" to "You can't write here right now."), model.waiting)
        assertEquals("and the chat says why", ChatWriting.NotFriends, model.now.conversation!!.writing)
        assertFalse("from then on nothing starts", model.says("two"))
    }

    @Test fun `what you answered is gone, so the next try answers nothing`() = opened { model ->
        model.replyTo = model.now.said!!.messages.last()
        chats.said = chats.said.mapValues { (_, all) -> all.map { if (it.id == "a-4") it.copy(state = ChatState.Deleted, body = null) else it } }
        model.says("one")
        assertEquals(listOf("one" to "The message you replied to is gone."), model.waiting)
        assertNull(model.now.going.single().replyTo)
        model.again(model.now.going.single())
        assertEquals("one", model.words.last())
    }

    // Changing

    private fun ChatModel.message(id: String) = now.said!!.messages.first { it.id == id }

    @Test fun `a reaction shows at once, and goes back with a word when it can't be saved`() = opened { model ->
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("react")) held.await() }
        model.react(model.message("a-4"), "love", true)
        assertEquals(listOf(ChatReaction("love", 1, mine = true)), model.message("a-4").reactions)
        held.complete(Unit)
        assertEquals(listOf(ChatReaction("love", 1, mine = true)), model.message("a-4").reactions)
        fails("react", broken)
        model.react(model.message("a-4"), "love", false)
        assertEquals(listOf(ChatReaction("love", 1, mine = true)), model.message("a-4").reactions)
        assertEquals("Couldn't save your reaction. Try again.", notes.now.value!!.text)
    }

    @Test fun `a change shows as the database has it, also far back`() = runBlocking {
        many(0, 60).forEach { chats.put("chat-ana", it) }
        chats.page = 50
        val model = model()
        model.load()
        model.earlier()
        assertEquals(64, model.words.size)
        model.cover(model.message("a-1"), SALT_ID)
        assertEquals(SALT_BOOK to 41.0, model.message("a-1").run { book to percent })
        model.react(model.message("a-1"), "love", true)
        assertEquals(listOf(ChatReaction("love", 1, mine = true)), model.message("a-1").reactions)
        assertEquals(64, model.words.size)
    }

    @Test fun `what an admin and a writer can do`() = opened("chat-tide") { model ->
        model.reveal(model.message("t-3"))
        assertEquals(ChatState.Open, model.message("t-3").state)
        model.uncover(model.message("t-3"))
        assertNull(model.message("t-3").book)
        model.hide(model.message("t-4"), true)
        assertTrue(model.message("t-4").hidden)
        assertEquals(Outcome.Saved, model.edit(model.message("t-2"), " Who brings them? "))
        assertEquals("Who brings them?", model.message("t-2").body)
        assertEquals(Outcome.Saved, model.delete(model.message("t-2")))
        assertEquals(ChatState.Deleted, model.message("t-2").state)
        assertEquals("already gone is what you wanted", Outcome.Saved, model.delete(model.message("t-2")))
        assertEquals(Outcome.Failed("That message is gone."), model.edit(model.message("t-2"), "More"))
        assertNull(notes.now.value)
        model.cover(model.message("t-2"), SALT_ID)
        assertEquals("That message is gone.", notes.now.value!!.text)
    }

    @Test fun `what couldn't be changed says so`() = opened("chat-tide") { model ->
        service.before = { if (!it.startsWith("chat") && !it.startsWith("messages")) throw broken }
        fun note() = notes.now.value?.text.also { notes.clear() }
        model.cover(model.message("t-2"), SALT_ID)
        assertEquals("Couldn't cover that message. Try again.", note())
        model.uncover(model.message("t-3"))
        assertEquals("Couldn't uncover that message. Try again.", note())
        model.reveal(model.message("t-3"))
        assertEquals("Couldn't show that message. Try again.", note())
        model.hide(model.message("t-4"), true)
        assertEquals("Couldn't change that. Try again.", note())
        model.mute(true)
        assertEquals("Couldn't change that. Try again.", note())
        assertFalse(model.now.conversation!!.muted)
        assertEquals(Outcome.Failed("Couldn't delete that message. Try again."), model.delete(model.message("t-2")))
        assertEquals(Outcome.Failed("Couldn't save that edit. Try again."), model.edit(model.message("t-2"), "More"))
        assertEquals(Outcome.Failed("Couldn't send the report. Try again."), model.report(model.message("t-4"), ReportReason.entries.first(), ""))
        service.before = { throw offline }
        assertEquals(Outcome.Failed(BookActions.OFFLINE), model.delete(model.message("t-2")))
    }

    @Test fun `muted it says so, and the counts are asked again`() = opened("chat-tide") { model ->
        model.mute(true)
        assertTrue(model.now.conversation!!.muted)
        assertEquals(1, told)
    }

    @Test fun `put out of the club while you do something closes it`() = opened("chat-tide") { model ->
        chats.all = emptyList()
        service.before = { if (it.startsWith("hide")) throw no }
        model.hide(model.message("t-4"), true)
        assertTrue(model.now.gone)
    }
}
