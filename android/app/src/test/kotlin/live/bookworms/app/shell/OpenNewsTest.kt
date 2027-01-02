package live.bookworms.app.shell

import android.app.NotificationManager
import android.content.Context
import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ApplicationProvider
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.clubs.withTalk
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.GuestbookNote
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withActivity
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.row
import live.bookworms.app.notifications.news
import live.bookworms.app.notifications.withNews
import live.bookworms.app.push.AlertTray
import live.bookworms.app.push.Alerts
import live.bookworms.app.push.LocalAlerts
import live.bookworms.app.push.PretendLine
import live.bookworms.app.push.PretendSays
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.Alert
import live.bookworms.rules.Seen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** What's new for you, in the whole app: what it brings along, and where it leads. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class OpenNewsTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }.withPeople().withClubs().withTalk().withActivity().withNews()
    private val places = Places()
    private var time = NOON

    // What Google brings to the phone
    private val tray = AlertTray(ApplicationProvider.getApplicationContext())
    private val line = PretendLine()
    private val alerts by lazy {
        val context = ApplicationProvider.getApplicationContext<Context>()
        Alerts(line, PretendSays(allows = true), context.getSharedPreferences("alerts", Context.MODE_PRIVATE), { service }, CoroutineScope(Dispatchers.Main), "0.1 (1)", tray)
    }
    private val shade = ApplicationProvider.getApplicationContext<Context>().getSystemService(NotificationManager::class.java)

    private fun arrives(id: String, kind: String, path: String, group: String = id) =
        alerts.arrived(mapOf("id" to id, "title" to "Something new", "kind" to kind, "group" to group, "href" to path, "reader" to Alert.mark(ME, line.number)))

    private fun show() {
        page.setContent { CompositionLocalProvider(LocalAlerts provides alerts) { BookWormsTheme { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), places, { LocalDateTime.ofInstant(time, ZoneId.systemDefault()) }) { } } } }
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

    private fun line(words: String) = page.onNode(hasClickAction() and hasContentDescription(words, substring = true) and !hasContentDescription("Mark read", substring = true))
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun theList() = page.runOnIdle { places.open(NotificationsKey) }

    @Test fun `somebody's page opens over the list, and Back leads there again`() {
        show()
        theList()
        appears("Earlier")
        line("Leo Park accepted").press()
        appears("@leo_reads")
        page.runOnIdle { page.activity.onBackPressedDispatcher.onBackPressed() }
        appears("Earlier")
    }

    @Test fun `a request leads to Social, where it's answered`() {
        show()
        theList()
        appears("Earlier")
        line("Mia Chen").press()
        until { places.tab == Tab.Social }
        appears("Accept")
    }

    @Test fun `a note in your guestbook leads to your own page, at the guestbook`() {
        service.guestbooks = mapOf(ME to listOf(GuestbookNote("n1", "Nice shelf.", before(12), service.somebody("ana"), null)))
        service.books = List(40) { row("Book $it", "finished") }
        service.notifications = listOf(news("n-book", "guestbook", """{"actor_ids":["ana"],"actor_name":"Ana Reyes","profile_username":"sam","snippet":"Nice shelf."}"""))
        show()
        theList()
        appears("New")
        line("guestbook").press()
        until { places.tab == Tab.You }
        appears("Nice shelf.")
        until { places.landing == null }
        page.onNode(hasText("Nice shelf.")).assertIsDisplayed()
    }

    // What you came to see needn't be read in the list as well

    private fun seen() = service.asked.filter { it.startsWith("markSeen") }

    @Test fun `a page marks what's new about it as read`() {
        val pages = mapOf<OpenedPage, Seen>(
            ClubKey("tide") to Seen.Club("tide"), DiscussionKey("tide", "cb-salt") to Seen.Discussion("cb-salt"), LeagueKey() to Seen.Friends, LendingKey to Seen.Friends,
        )
        show()
        for ((key, what) in pages) {
            page.runOnIdle { service.asked.clear(); places.open(key) }
            until { seen().isNotEmpty() }
            assertEquals("$key", listOf("markSeen $what"), seen())
        }
    }

    @Test fun `Social does with your friends' part, and not with your clubs`() {
        show()
        page.runOnIdle { places.turn(SocialPart.Clubs); places.select(Tab.Social) }
        appears("Clubs, 2 new")
        assertEquals(emptyList<String>(), seen())
        page.runOnIdle { places.turn(SocialPart.Friends) }
        until { seen() == listOf("markSeen ${Seen.Friends}") }
    }

    @Test fun `what came in while the app was away is read too when it's back`() {
        show()
        page.runOnIdle { places.open(ClubKey("tide")) }
        until { seen().isNotEmpty() }
        service.notifications = service.notifications + news("n-new", "club_join", """{"actor_ids":["leo"]}""", club = "tide")
        comesBack()
        until { seen().isNotEmpty() }
        assertTrue(service.notifications.single { it.id == "n-new" }.readAt != null)
    }

    @Test fun `what couldn't be shown stays new`() {
        service.before = { if (it.startsWith("club ") || it.startsWith("discussion") || it.startsWith("friendsLending") || it == "duels") throw BackendError(500, "XX000", "no") }
        show()
        for (key in listOf<OpenedPage>(ClubKey("tide"), DiscussionKey("tide", "cb-salt"), LeagueKey(), LendingKey)) {
            page.runOnIdle { places.open(key) }
            page.waitForIdle()
        }
        assertEquals(emptyList<String>(), seen())
    }

    private fun registered() {
        shadowOf(shade).setNotificationsEnabled(true)
        page.runOnIdle { alerts.entered(ME) }
        until { alerts.whose() != null }
    }

    @Test fun `an alert that arrives brings its news along`() {
        show()
        registered()
        until { "badges" in service.asked }
        service.notifications = service.notifications + news("n-new", "club_join", """{"actor_ids":["leo"]}""", club = "tide")
        page.runOnIdle { service.asked.clear(); arrives("n-new", "club_join", "/clubs") }
        until { "badges" in service.asked && "myClubs" in service.asked }
        assertEquals(1, shade.activeNotifications.size)
    }

    @Test fun `what's read in the app leaves the phone's shade`() {
        time = Instant.now().plusSeconds(5)
        show()
        registered()
        theList()
        appears("New")
        page.runOnIdle {
            arrives("n-reply", "reply", "/clubs")
            arrives("n-cheer", "cheer", "/friends")
            arrives("older", "club_join", "/clubs")
            arrives("m", "message", "/messages/$CHAT", "chat:$CHAT")
        }
        assertEquals(4, shade.activeNotifications.size)
        page.waitForIdle()
        page.onAllNodes(hasContentDescription("Mark read: ", substring = true)).onFirst().press()
        until { "n-reply" !in shade.activeNotifications.map { it.tag } }
        assertEquals(3, shade.activeNotifications.size)
        page.onNode(hasText("Mark all read")).press()
        until { shade.activeNotifications.map { it.tag } == listOf("chat:$CHAT") }
        page.runOnIdle { places.chat(CHAT) }
        until { shade.activeNotifications.isEmpty() }
        page.runOnIdle { arrives("m", "message", "/messages/$CHAT", "chat:$CHAT") }
        assertEquals("the chat in front of you", 0, shade.activeNotifications.size)
        page.runOnIdle { places.back() }
        page.waitForIdle()
        page.runOnIdle { arrives("m", "message", "/messages/$CHAT", "chat:$CHAT") }
        assertEquals(1, shade.activeNotifications.size)
    }

    private companion object {
        const val CHAT = "44444444-4444-4444-8444-444444444444"
    }

    @Test fun `what readers reported is on the website`() {
        service.notifications = listOf(news("n-report", "report", "{}"))
        show()
        theList()
        appears("New")
        page.onAllNodes(hasClickAction() and hasContentDescription("New: ", substring = true)).onFirst().press()
        page.waitForIdle()
        assertEquals("https://bookworms.live/reports", shadowOf(page.activity).nextStartedActivity?.dataString)
    }
}
