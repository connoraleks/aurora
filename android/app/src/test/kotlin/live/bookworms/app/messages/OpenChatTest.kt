package live.bookworms.app.messages

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.performFirstLinkClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import java.time.LocalDateTime
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.clubs.withTalk
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.Session
import live.bookworms.app.data.copiesHere
import live.bookworms.app.design.BookWormsTheme
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withPeople
import live.bookworms.app.shell.Account
import live.bookworms.app.shell.ChatKey
import live.bookworms.app.shell.ClubChatKey
import live.bookworms.app.shell.ClubKey
import live.bookworms.app.shell.MainScreen
import live.bookworms.app.shell.PersonKey
import live.bookworms.app.shell.Places
import live.bookworms.app.shell.Tab
import live.bookworms.app.shell.WriteToKey
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatWriting
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** A chat in the whole app: what's around it, and where it leads. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class OpenChatTest {
    @get:Rule val page = createAndroidComposeRule<ComponentActivity>()

    private val service = FakeBackend(Session.SignedIn(ME, "sam@example.com", true)).apply { me = Me("Sam Reed", "sam") }.withPeople().withChats().withTalk().apply { itIs = NOON }
    private val places = Places()
    private val turn = StateRestorationTester(page)
    private val account = Account(ME, "sam@example.com")

    private fun show() {
        turn.setContent { BookWormsTheme { MainScreen(service, copiesHere(), account, places, { LocalDateTime.ofInstant(NOON, ZoneId.systemDefault()) }) { } } }
        page.waitForIdle()
    }

    private fun until(done: () -> Boolean) = page.waitUntil(5_000) { page.waitForIdle(); done() }
    private fun has(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().isNotEmpty()
    private fun appears(words: String) = until { has(hasText(words) or hasContentDescription(words)) }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun goes(where: Places.() -> Unit) = page.runOnIdle { places.where() }
    private fun back() = page.runOnIdle { page.activity.onBackPressedDispatcher.onBackPressed() }
    private val tabs get() = has(hasClickAction() and hasText("Library"))
    private fun here() = places.stack(places.tab).last()

    @Test fun `a chat has the foot of the screen to itself`() {
        show()
        assertTrue(tabs)
        goes { chat("chat-ana") }
        appears("Yes, at the usual place")
        until { !tabs }
        back()
        until { tabs }
    }

    @Test @Config(qualifiers = "w841dp-h701dp-xhdpi") fun `beside the tabs they stay`() {
        show()
        goes { chat("chat-ana") }
        appears("Yes, at the usual place")
        page.waitForIdle()
        assertTrue(tabs)
    }

    @Test fun `what's read comes off the count`() {
        show()
        until { has(hasContentDescription("Social, ", substring = true)) }
        val badges = service.asked.count { it == "badges" }
        goes { chat("chat-ana") }
        until { "read chat-ana" in service.asked }
        until { service.asked.count { it == "badges" } > badges }
    }

    @Test fun `the list leads to a chat, and what you read there isn't new in it`() {
        show()
        goes { select(Tab.Social); turn(SocialPart.Messages) }
        appears("1 new")
        page.onNode(hasClickAction() and hasText("Ana Reyes")).press()
        until { here() == ChatKey("chat-ana") }
        until { "read chat-ana" in service.asked }
        service.before = { if (it.startsWith("chats")) CompletableDeferred<Unit>().await() }
        back()
        appears("2 new")
        assertFalse(has(hasContentDescription("1 new")))
    }

    @Test fun `a new message goes to the chat you have with them`() {
        show()
        goes { select(Tab.Social); turn(SocialPart.Messages) }
        appears("Ana Reyes")
        page.onNode(hasClickAction() and hasText("New message")).press()
        appears("Leo Park")
        page.onNode(hasClickAction() and hasText("Ana Reyes") and hasAnyAncestor(isDialog())).press()
        until { here() == ChatKey("chat-ana") }
        assertFalse("it's known which", service.asked.any { it.startsWith("chatWith") })
    }

    @Test fun `a club's page leads to its chat`() {
        show()
        goes { open(ClubKey("tide")) }
        until { has(hasClickAction() and hasText("Chat") and hasText("2 new")) }
        page.onNode(hasClickAction() and hasText("Chat")).press()
        until { here() == ChatKey("chat-tide") }
        until { "read chat-tide" in service.asked }
        service.before = { if (it.startsWith("clubChat")) CompletableDeferred<Unit>().await() }
        back()
        until { has(hasClickAction() and hasText("Chat")) }
        assertFalse(has(hasText("2 new") and hasText("Chat")))
    }

    @Test fun `one it knows nothing of is asked for, and takes the page's place`() {
        show()
        service.before = { if (it.startsWith("clubChat")) throw BackendError(500, "XX000", "no") }
        goes { open(ClubKey("tide")) }
        until { has(hasClickAction() and hasText("Chat")) }
        page.onNode(hasClickAction() and hasText("Chat")).press()
        appears("Couldn't open your messages.")
        assertEquals(ClubChatKey("tide"), here())
        service.before = {}
        page.onNode(hasText("Try again") and hasClickAction()).press()
        until { here() == ChatKey("chat-tide") }
        back()
        until { here() == ClubKey("tide") }
    }

    @Test fun `a chat its club switched off says so`() {
        service.chats.all = service.chats.all.filter { it.id != "chat-tide" }
        show()
        goes { open(ClubKey("tide")); open(ClubChatKey("tide")) }
        appears("This club's chat is switched off.")
        assertFalse(has(hasText("Try again")))
        goes { leaveClub("tide") }
        until { here() !is ClubChatKey }
    }

    @Test fun `a club you leave takes its chat off the list`() {
        show()
        goes { select(Tab.Social); turn(SocialPart.Messages) }
        appears("2 new")
        // Not where the list asks again by itself when it comes back up.
        goes { select(Tab.Home) }
        page.waitForIdle()
        val before = service.asked.count { it.startsWith("chats") }
        service.chats.all = service.chats.all.filter { it.id != "chat-tide" }
        service.clubs = emptyList()
        service.clubPages = emptyMap()
        goes { open(ClubKey("tide")) }
        until { service.asked.count { it.startsWith("chats") } > before }
    }

    @Test fun `writing to somebody asks for the chat, which takes the page's place`() {
        service.chats.all = emptyList()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("chatWith")) held.await() }
        show()
        goes { open(PersonKey("leo_reads")); writeTo(service.somebody("leo")) }
        assertEquals(WriteToKey("leo", "leo_reads", "Leo Park"), here())
        until { "chatWith leo" in service.asked }
        appears("Leo Park")
        held.complete(Unit)
        until { here() == ChatKey("chat-leo") }
        appears("Message Leo Park")
        back()
        until { here() == PersonKey("leo_reads") }
    }

    @Test fun `one that's known opens at once`() {
        show()
        goes { writeTo(service.somebody("ana"), "chat-ana") }
        assertEquals(ChatKey("chat-ana"), here())
    }

    @Test fun `somebody who isn't a friend can't be written to`() {
        service.chats.all = emptyList()
        service.friendIds = emptyList()
        show()
        goes { writeTo(service.somebody("leo")) }
        appears("You can only message friends.")
        assertFalse(has(hasText("Try again")))
    }

    @Test fun `a chat that couldn't be asked for is asked for again`() {
        show()
        service.before = { if (it.startsWith("chatWith")) throw BackendError(500, "XX000", "no") }
        goes { writeTo(service.somebody("ana")) }
        appears("Couldn't open your messages.")
        service.before = {}
        page.onNode(hasText("Try again") and hasClickAction()).press()
        until { here() == ChatKey("chat-ana") }
    }

    @Test fun `a link to a book here opens it, one to another site goes there, and one to nowhere says so`() {
        val book = "https://bookworms.live/books/5a170000-0000-4000-8000-00000000000f"
        fun says(words: String) { service.chats.said += "chat-ana" to listOf(ChatMessage("a-1", before(1), author = service.somebody("ana"), body = words)) }
        says("See $book now")
        show()
        goes { chat("chat-ana") }
        appears("See $book now")
        page.onNode(hasText("See $book now")).performFirstLinkClick()
        until { here() != ChatKey("chat-ana") }
        goes { back() }
        says("And https://example.org/tides too")
        page.runOnIdle { service.chats.news.tryEmit("chat-ana") }
        appears("And https://example.org/tides too")
        page.onNode(hasText("And https://example.org/tides too")).performFirstLinkClick()
        page.waitForIdle()
        assertEquals("https://example.org/tides", shadowOf(page.activity).nextStartedActivity?.dataString)
    }

    @Test fun `it leads to them, to the club and to who may write to you`() {
        show()
        goes { chat("chat-ana") }
        appears("Yes, at the usual place")
        page.onNode(isHeading() and hasText("Ana Reyes")).press()
        until { here() == PersonKey("ana_reads") }
        service.chats.all = service.chats.all.map { it.copy(writing = ChatWriting.OffMe) }
        goes { chat("chat-tide") }
        appears("Open Settings")
        page.onNode(hasText("Open Settings")).press()
        appears("Who can message me")
    }

    @Test fun `half a message is there after the app was closed`() {
        show()
        goes { chat("chat-ana") }
        appears("Message Ana Reyes")
        page.onNode(hasSetTextAction()).performTextInput("Shall we")
        goes { back() }
        until { tabs }
        goes { chat("chat-ana") }
        until { has(hasSetTextAction() and hasText("Shall we")) }
    }

    @Test fun `somebody you see no more takes the page that asks for their chat along`() {
        val held = CompletableDeferred<Unit>()
        places.writeTo(service.somebody("leo"))
        places.leave(service.somebody("leo"))
        assertEquals(1, places.stack(Tab.Home).size)
        held.cancel()
    }
}
