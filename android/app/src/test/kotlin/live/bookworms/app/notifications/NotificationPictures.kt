package live.bookworms.app.notifications

import androidx.compose.ui.test.hasText
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.picture
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withPeople
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.NotificationsKey
import live.bookworms.app.shell.Places
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class NotificationPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().withClubs().withNews().apply { me = Me("Sam Reed", "sam") }
    private val copies = copiesHere()

    @Test fun `the bell's list, in the app`() = picture("notifications", until = hasText("Mark all read")) {
        MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply { open(NotificationsKey) }, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {}
    }
}
