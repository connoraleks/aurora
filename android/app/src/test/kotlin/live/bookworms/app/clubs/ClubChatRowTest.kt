package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import java.time.ZoneOffset
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.before
import live.bookworms.app.messages.withChats
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ClubTab
import live.bookworms.rules.Conversation
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The way from a club's page into its chat. */
class ClubChatRowTest : OnClubs() {
    private val models = mutableListOf<ClubModel>()
    private val model get() = models.lastOrNull() ?: fresh()
    private val reads by lazy { ClubReads(service, yourClubs, model, "tide", notes) { "2026-12-31" } }
    private val meetings by lazy { MeetingsModel(service, model, yourClubs, store, "tide", ME, notes) { time } }
    private val chats get() = service.chats

    init {
        service.withChats().itIs = NOON
    }

    private fun fresh() = ClubModel(service, yourClubs, copies, ME, "tide", { store.lists.value?.blocked.orEmpty().mapTo(HashSet()) { it.id } }, messages.changed) { ZoneOffset.UTC }.also { models += it }
    private fun show() {
        runBlocking { store.load() }
        onClubs { ClubPage(model, reads, meetings, yourBooks, ME, clubDoors, { time }) { opened += "back" } }
        appears("Meetings")
    }

    private fun chat(change: (Conversation) -> Conversation) {
        chats.all = chats.all.map { if (it.id == "chat-tide") change(it) else it }
    }

    private val row get() = page.onNode(hasClickAction() and hasText("Chat"))
    private fun rowSays(vararg words: String) = row.fetchSemanticsNode().let { node -> words.all { hasText(it).matches(node) } }
    private fun fails() {
        service.before = { if (it.startsWith("clubChat")) throw BackendError(500, "XX000", "no") }
    }

    @Test fun `it says what was said last and how much is new, and leads there`() {
        show()
        assertTrue(rowSays("Leo Park: I will, like last time", "2 new"))
        row.performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("chat of tide, chat-tide"), opened)
    }

    @Test fun `the tab counts what's new in it, unless it's muted`() {
        show()
        turnTo(ClubTab.Shelf)
        until { has(hasContentDescription("Reading, 2 new")) }
        chat { it.copy(muted = true) }
        later { model.load() }
        until { !has(hasContentDescription("Reading, 2 new")) }
        turnTo(ClubTab.Reading)
        assertTrue(rowSays("Leo Park: I will, like last time"))
        assertFalse(has(hasText("2 new")))
    }

    @Test fun `one where nobody said anything asks you to begin`() {
        chats.said += "chat-tide" to emptyList()
        chat { it.copy(unread = 0) }
        show()
        assertTrue(rowSays("Say hello"))
    }

    @Test fun `a club without a chat has no such row`() {
        chats.all = chats.all.filter { it.id != "chat-tide" }
        show()
        assertFalse(has(hasClickAction() and hasText("Chat")))
    }

    @Test fun `when it can't be asked it says nothing about it, and still leads there`() {
        fails()
        show()
        assertFalse(has(hasText("Say hello")))
        row.performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("chat of tide, unknown"), opened)
    }

    @Test fun `what was known of it stays when it can't be asked, also from the phone`() {
        show()
        models.clear()
        service.before = { throw BackendError(null, "offline", "") }
        later { fresh().load() }
        until { models.last().page.value.numbers.chat?.chat?.unread == 2 }
    }

    @Test fun `once it's read nothing is new`() {
        show()
        later { messages.told(chats.all.single { it.id == "chat-tide" }.copy(unread = 0, last = chats.said.getValue("chat-tide").last())) }
        goes("2 new")
        assertTrue(rowSays("Leo Park: I will, like last time"))
    }

    @Test fun `another chat's news is none of its own`() {
        show()
        later { messages.told(chats.all.single { it.id == "chat-ana" }.copy(unread = 0)) }
        page.waitForIdle()
        assertTrue(rowSays("2 new"))
    }

    @Test fun `what somebody you blocked said last doesn't show from before`() {
        runBlocking {
            store.load()
            model.load()
        }
        fails()
        runBlocking { store.block(service.somebody("leo")) }
        show()
        assertFalse(has(says("like last time")))
        assertFalse(has(hasText("Say hello")))
    }

    @Test fun `others' swear words are covered`() {
        chats.said += "chat-tide" to listOf(ChatMessage("t-9", before(6), author = service.somebody("ana"), body = "What the shit"))
        show()
        assertTrue(has(says("Ana Reyes: What the")))
        assertFalse(has(says("shit")))
    }
}
