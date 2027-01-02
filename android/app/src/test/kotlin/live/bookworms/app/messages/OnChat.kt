package live.bookworms.app.messages

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.dp
import androidx.lifecycle.lifecycleScope
import java.time.Instant
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.library.row
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.Conversation

/** A chat on its page: with Ana, or Tidewater's. */
abstract class OnChat : OnPeople() {
    protected val chats get() = service.chats
    protected var told = 0
    protected val broken = BackendError(500, "XX000", "no")
    private val models = mutableMapOf<String, ChatModel>()

    init {
        service.withChats().itIs = NOON
        service.books = listOf(row("The Salt Road", percent = 41.0, id = "salt").let { it.copy(book = it.book.copy(id = SALT_ID)) })
    }

    protected fun model(id: String = "chat-ana") = models.getOrPut(id) { ChatModel(service, copies, ME, store, notes, id) { told++ } }

    /** As after Android closed the app. */
    protected fun forget() = models.clear()

    protected fun show(id: String = "chat-ana", covers: Boolean = true) {
        runBlocking { yourBooks.load() }
        shows { Page(id, covers) }
    }

    @Composable
    private fun Page(id: String, covers: Boolean) =
        CompositionLocalProvider(LocalPageRoom provides PaddingValues(start = 20.dp, end = 20.dp, top = 24.dp, bottom = 24.dp)) {
            ChatPage(
                model(id), ME, yourBooks,
                ChatDoors(person = { opened += "person $it" }, club = { opened += "club $it" }, book = { opened += "book $it" }, place = { opened += "$it" }, link = { opened += "link $it" }, settings = { opened += "settings" }),
                covers, { time },
            ) { opened += "back" }
        }

    protected fun ana(vararg messages: ChatMessage) {
        chats.said += "chat-ana" to messages.toList()
    }

    protected fun chat(id: String = "chat-ana", change: (Conversation) -> Conversation) {
        chats.all = chats.all.map { if (it.id == id) change(it) else it }
    }

    /** Number [n] of a long talk, one each minute up to now. */
    protected fun line(n: Int, of: Int, by: String = "ana", words: String = "Line $n") = ChatMessage("n-${1_000 + n}", "${NOON.minusSeconds(60L * (of - n))}", author = service.somebody(by), body = words)

    protected fun long(count: Int) = ana(*Array(count) { line(it + 1, count) })

    protected fun fails(part: String, error: BackendError = broken) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    protected fun asked(part: String) = service.asked.filter { it.startsWith(part) }
    protected fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    protected fun hears(words: String, at: Instant = NOON) = later { chats.says("chat-ana", words, at = at) }
    protected fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    protected val box get() = page.onNode(hasSetTextAction())

    protected fun writes(words: String) {
        appears("Message Ana Reyes")
        box.performTextInput(words)
    }
}
