package live.bookworms.app.push

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.hasText
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.row
import live.bookworms.app.messages.withChats
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** The app's own question about alerts, where it stands. */
@RunWith(RobolectricTestRunner::class)
class PushPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().withChats().apply {
        itIs = NOON
        me = Me("Sam Reed", "sam")
        books = listOf(row("The Salt Road", percent = 41.0, author = "Ines Duarte"))
    }
    private val copies = copiesHere()

    private fun draw(name: String, until: String, go: Places.() -> Unit = {}) {
        val alerts = pretendAlerts(service, AlertState.NotAsked)
        picture(name, until = hasText(until)) {
            CompositionLocalProvider(LocalAlerts provides alerts) {
                MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply(go), { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
            }
        }
    }

    @Test fun `on Home`() = draw("push-home", "Know when your club votes or posts")

    @Test fun `on a club's page`() = draw("push-club", "Know when your club votes or posts") {
        clubs()
        open(ClubKey("tide"))
    }

    @Test fun `in a chat with a friend`() = draw("push-chat", "Know when Ana writes") { chat("chat-ana") }
}
