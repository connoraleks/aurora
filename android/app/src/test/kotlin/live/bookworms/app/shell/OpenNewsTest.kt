package live.bookworms.app.shell

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import java.time.LocalDateTime
import java.time.ZoneId
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withActivity
import live.bookworms.app.friends.withPeople
import live.bookworms.app.notifications.news
import live.bookworms.app.notifications.withNews
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** What's new for you, in the whole app: what it brings along, and where it leads. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class OpenNewsTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }.withPeople().withClubs().withActivity().withNews()
    private val places = Places()
    private var time = NOON

    private fun show() {
        page.setContent { BookWormsTheme { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), places, { LocalDateTime.ofInstant(time, ZoneId.systemDefault()) }) { } } }
        page.waitForIdle()
    }

    private fun until(done: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); done() }
    private fun appears(words: String) = until { page.onAllNodes(hasText(words) or hasContentDescription(words)).fetchSemanticsNodes().isNotEmpty() }

    /** The phone did something else for a minute. */
    private fun comesBack() {
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        time = time.plusSeconds(60)
        service.asked.clear()
        page.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
    }

    @Test fun `what's new about friends and clubs brings them along`() {
        show()
        until { "badges" in service.asked }
        comesBack()
        until { "badges" in service.asked }
        page.waitForIdle()
        assertEquals("nothing came in", 0, service.asked.count { it == "myClubs" })

        service.notifications = service.notifications + news("n-new", "club_join", """{"actor_ids":["leo"]}""", club = "tide")
        comesBack()
        until { "myClubs" in service.asked }
    }
}
