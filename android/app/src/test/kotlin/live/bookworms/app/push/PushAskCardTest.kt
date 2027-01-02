package live.bookworms.app.push

import android.Manifest
import android.content.Context
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import androidx.core.app.ActivityOptionsCompat
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ApplicationProvider
import java.time.Duration
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import live.bookworms.app.clubs.withVote
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.withPeople
import live.bookworms.app.library.row
import live.bookworms.app.messages.withChats
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ClubKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.VoteKey
import live.bookworms.rules.ChatWriting
import live.bookworms.rules.PushAsk.Place
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

private const val CLUB = "Know when your club votes or posts"
private const val FRIEND = "Know when a friend writes"
private const val BANNER = "Know when Ana writes"

/** The app's own question about alerts: where it stands, and what comes of each answer. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class PushAskCardTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).withPeople().withChats().apply {
        me = Me("Sam Reed", "sam")
        itIs = NOON
        books = listOf(row("Emma", "reading", 20.0))
    }
    private val places = Places()
    private var time = NOON
    private val line = PretendLine()
    private val says = PretendSays()
    private val told = ApplicationProvider.getApplicationContext<Context>().getSharedPreferences("alerts", Context.MODE_PRIVATE)
    private val alerts by lazy { Alerts(line, says, told, { service }, CoroutineScope(Dispatchers.Main), "0.1 (1)", AlertTray(ApplicationProvider.getApplicationContext()), { time }, { ZoneId.of("UTC") }).also { it.entered(ME) } }

    /** Android's own question, and what's tapped in it. */
    private val asked = mutableListOf<Any?>()
    private var answer = true
    private val registry = object : ActivityResultRegistryOwner {
        override val activityResultRegistry = object : ActivityResultRegistry() {
            override fun <I, O> onLaunch(requestCode: Int, contract: ActivityResultContract<I, O>, input: I, options: ActivityOptionsCompat?) {
                asked += input
                says.allows = answer
                dispatchResult(requestCode, answer)
            }
        }
    }

    @Composable
    private fun Here(alerts: Alerts?, content: @Composable () -> Unit) =
        CompositionLocalProvider(LocalAlerts provides alerts, LocalActivityResultRegistryOwner provides registry) { BookWormsTheme(content = content) }

    private fun show(with: Alerts? = alerts) {
        page.setContent { Here(with) { MainScreen(service, copiesHere(), Account(ME, "sam@example.com"), places, { LocalDateTime.ofInstant(time, ZoneId.systemDefault()) }) { } } }
        page.waitForIdle()
    }

    private fun until(done: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); done() }
    private fun has(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty()
    private fun there(words: String) = has(hasText(words, substring = true) or hasContentDescription(words, substring = true))
    private fun appears(words: String) = until { there(words) }
    private fun goes(words: String) = until { !there(words) }
    private fun press(name: String) = page.onNode(hasClickAction() and (hasText(name) or hasContentDescription(name))).performSemanticsAction(SemanticsActions.OnClick)
    private fun lead(where: Places.() -> Unit) = page.runOnIdle { places.where() }

    // Where

    @Test fun `on Home, for whoever is in a club`() {
        show()
        appears(CLUB)
        appears("Votes, meetings, replies, and the first new message in the chat. You can choose which in Settings.")
        until { alerts.ask.value.place == Place.Home }
        page.everyTargetIsBigEnough()
    }

    @Test fun `on Home, for whoever has friends and no club yet`() {
        service.clubs = emptyList()
        show()
        appears(FRIEND)
        appears("Messages and friend requests. You can choose which in Settings.")
        assertFalse(there(CLUB))
    }

    @Test fun `not on Home with nobody to hear from, and not in a copy without push`() {
        service.clubs = emptyList()
        service.friendIds = emptyList()
        service.readers = emptyList()
        show()
        until { "myClubs" in service.asked && "friendships" in service.asked }
        page.waitForIdle()
        assertFalse(there("Know when"))
        assertNull(alerts.ask.value.place)
    }

    @Test fun `not on Home before it knows whether they're in a club`() {
        val known = CompletableDeferred<Unit>()
        service.before = { if (it == "myClubs") known.await() }
        show()
        until { "myClubs" in service.asked && "friendships" in service.asked }
        appears("Emma")
        assertFalse(there("Know when"))
        known.complete(Unit)
        appears(CLUB)
    }

    @Test fun `a copy without push asks nowhere`() {
        show(with = null)
        appears("Emma")
        for (where in listOf<Places.() -> Unit>({ open(ClubKey("tide")) }, { chat("chat-ana") })) {
            lead(where)
            until { "club tide" in service.asked }
            page.waitForIdle()
            assertFalse(there("Know when"))
        }
    }

    @Test fun `a club's page takes it over from Home`() {
        show()
        appears(CLUB)
        until { alerts.ask.value.place == Place.Home }
        lead { open(ClubKey("tide")) }
        until { alerts.ask.value.place == Place.Club }
        appears(CLUB)
        lead { back() }
        goes(CLUB)
        assertFalse("one place at a time", there("Know when"))
    }

    @Test fun `a vote has it under the round that's open`() {
        service.withVote(VoteStatus.Nominating)
        places.open(VoteKey("tide"))
        show()
        appears("February pick")
        appears(CLUB)
        page.onNodeWithText(CLUB).performScrollTo()
        until { alerts.ask.value.place == Place.Vote }
    }

    @Test fun `a page without a vote has nothing to know about`() {
        service.votes = emptyMap()
        places.open(VoteKey("tide"))
        show()
        appears("Start")
        page.waitForIdle()
        assertFalse(there(CLUB))
    }

    // In a chat

    @Test fun `a chat with a friend has it as one line`() {
        places.chat("chat-ana")
        show()
        appears(BANNER)
        until { alerts.ask.value.place == Place.Chat }
        page.everyTargetIsBigEnough()
        press("Turn on notifications")
        goes(BANNER)
        assertEquals(listOf<Any?>(Manifest.permission.POST_NOTIFICATIONS), asked)
    }

    @Test fun `a club's chat leaves it to the club's page`() {
        places.chat("chat-tide")
        show()
        appears("I will, like last time")
        page.waitForIdle()
        assertFalse(there("Know when"))
    }

    @Test fun `not where nothing was said yet`() {
        service.chats.said += "chat-ana" to emptyList()
        places.chat("chat-ana")
        show()
        until { has(hasContentDescription("Message Ana", substring = true) or hasText("Message Ana", substring = true)) }
        page.waitForIdle()
        assertFalse(there("Know when"))
    }

    @Test fun `and not where you can't write`() {
        service.chats.all = service.chats.all.map { if (it.id == "chat-ana") it.copy(writing = ChatWriting.OffMe) else it }
        places.chat("chat-ana")
        show()
        appears("Open Settings")
        assertFalse(there("Know when"))
    }

    // What they say

    @Test fun `Turn on has Android ask, and a yes puts this phone on the list`() {
        show()
        appears(CLUB)
        press("Turn on notifications")
        goes(CLUB)
        assertEquals(listOf<Any?>(Manifest.permission.POST_NOTIFICATIONS), asked)
        assertEquals(AlertState.On, alerts.state.value)
        until { alerts.whose() != null }
    }

    @Test fun `and a no is one everywhere`() {
        answer = false
        show()
        appears(CLUB)
        press("Turn on notifications")
        goes(CLUB)
        assertEquals(AlertState.Off, alerts.state.value)
        lead { open(ClubKey("tide")) }
        until { "club tide" in service.asked }
        page.waitForIdle()
        assertFalse(there(CLUB))
        assertTrue(service.asked.none { "Phone" in it })
    }

    @Test fun `a phone that doesn't ask takes the reader's word`() {
        says.allows = true
        val old = Alerts(line, PretendSays(allows = true, mustAsk = false), told, { service }, CoroutineScope(Dispatchers.Main), "0.1 (1)", AlertTray(ApplicationProvider.getApplicationContext())).also { it.entered(ME) }
        show(old)
        appears(CLUB)
        press("Turn on notifications")
        goes(CLUB)
        assertEquals(emptyList<Any?>(), asked)
        assertEquals(AlertState.On, old.state.value)
    }

    @Test fun `Not now puts it away for two weeks, and the second time is the last`() {
        places.open(ClubKey("tide"))
        show()
        appears(CLUB)
        press("Not now")
        goes(CLUB)
        assertEquals(AlertState.NotAsked, alerts.state.value)
        time += Duration.ofDays(15)
        comesBack()
        appears(CLUB)
        assertFalse(there("Not now"))
        press("Don't ask again")
        goes(CLUB)
        time += Duration.ofDays(400)
        comesBack()
        assertFalse(there(CLUB))
    }

    private fun comesBack() {
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        page.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        page.waitForIdle()
    }

    // When it counts as seen

    @Test fun `it counts once half of it is on screen, and once more each day`() {
        page.setContent {
            Here(alerts) {
                Column(Modifier.height(400.dp).verticalScroll(rememberScrollState())) {
                    Spacer(Modifier.size(1_500.dp))
                    PushAskCard(Place.Club)
                    Spacer(Modifier.size(1_500.dp))
                }
            }
        }
        page.waitForIdle()
        comesBack()
        assertNull("far down the page", alerts.ask.value.place)
        // It starts 700 under what shows, and is some 200 high.
        scrolls(620f)
        assertNull("its edge", alerts.ask.value.place)
        scrolls(200f)
        assertEquals(Place.Club, alerts.ask.value.place)
        assertEquals(1, alerts.ask.value.days)
        comesBack()
        assertEquals(1, alerts.ask.value.days)
        time += Duration.ofDays(1)
        comesBack()
        assertEquals(2, alerts.ask.value.days)
        time += Duration.ofDays(1)
        comesBack()
        assertEquals(3, alerts.ask.value.days)
        time += Duration.ofDays(1)
        comesBack()
        goes(CLUB)
    }

    private fun scrolls(dp: Float) {
        page.onNode(hasScrollAction()).performSemanticsAction(SemanticsActions.ScrollBy) { it(0f, dp * 2) }
        page.waitForIdle()
    }
}
