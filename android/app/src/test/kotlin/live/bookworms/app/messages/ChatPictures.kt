package live.bookworms.app.messages

import androidx.compose.runtime.Composable
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.rules.ChatMessage
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ChatPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().withChats().apply {
        itIs = NOON
        me = Me("Sam Reed", "sam")
        books = listOf(row("The Salt Road", percent = 41.0, author = "Ines Duarte").let { it.copy(book = it.book.copy(id = SALT_ID)) })
    }
    private val copies = copiesHere()

    private fun app(places: Places.() -> Unit): @Composable () -> Unit = { MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply(places), { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }

    @Test fun `messages with a friend`() {
        service.chats.said += "chat-ana" to service.chats.said.getValue("chat-ana") + ChatMessage("a-5", before(5), author = service.somebody("ana"), body = "And this next? https://bookworms.live/books/$SALT_ID")
        picture("chat-friend", until = hasText("Yes, at the usual place"), content = app { chat("chat-ana") })
    }

    @Test fun `a club's chat`() = picture("chat-club", until = hasText("I will, like last time"), content = app { chat("chat-tide") })

    @Test fun `what you can do with a message`() = picture(
        "chat-menu", until = hasText("I will, like last time"), then = { onNode(hasText("I will, like last time") and hasClickAction()).performSemanticsAction(SemanticsActions.OnClick) }, content = app { chat("chat-tide") },
    )
}
