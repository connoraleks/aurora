package live.bookworms.app.notifications

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.hasContentDescription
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
import live.bookworms.app.library.row
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.NotificationsKey
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.social.SocialPart
import live.bookworms.app.stats.someStats
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class NotificationPictures {
    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().withClubs().withNews().apply { me = Me("Sam Reed", "sam") }
    private val copies = copiesHere()

    private fun app(places: Places.() -> Unit): @Composable () -> Unit = { MainScreen(service, copies, Account(ME, "sam@example.com"), Places().apply(places), { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) {} }

    @Test fun `the bell's list, in the app`() = picture("notifications", until = hasText("Mark all read"), content = app { open(NotificationsKey) })

    @Test fun `the bell and the counts on Social`() = picture("notifications-social", until = hasContentDescription("Clubs, 2 new"), content = app { turn(SocialPart.Clubs); select(Tab.Social) })

    @Test fun `what's new for you on Home`() {
        service.books = listOf(row("Piranesi", percent = 41.8, author = "Susanna Clarke"))
        service.stats = someStats
        service.notifications = service.notifications + news("n-joins", "friend_accepted", """{"actor_ids":["leo"],"actor_name":"Leo Park","username":"leo_reads"}""", "2026-12-28T12:00:00+00:00")
        picture("home-new", until = hasText("New for you"), content = app {})
    }

    @Test fun `the bell in the Library`() = picture("notifications-library", until = hasContentDescription("Notifications, 5 unread"), content = app { select(Tab.Library) })
}
