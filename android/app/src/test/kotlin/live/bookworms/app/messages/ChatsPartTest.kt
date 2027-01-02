package live.bookworms.app.messages

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.friends.before
import live.bookworms.app.social.SocialPage
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.Badges
import live.bookworms.rules.ChatKind
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.Conversation
import live.bookworms.rules.Person
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Social's Messages half, and writing to a friend from there. */
class ChatsPartTest : OnPeople() {
    private var part by mutableStateOf(SocialPart.Messages)
    private var badges by mutableStateOf(Badges())
    private var covers = true
    private val chats get() = service.chats
    private val broken = BackendError(500, "XX000", "no")
    private val offline = BackendError(null, "offline", "")

    init {
        service.withChats().itIs = NOON
    }

    private fun show() = shows { SocialPage(part, { part = it }, activity, store, doors, covers, clubs, league, {}, between, buddies, loans, adding, messages, now = { time }, badges = badges) }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun row(name: String) = page.onNode(hasClickAction() and hasText(name))
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun fails(part: String, error: BackendError = broken) {
        service.before = { if (it.startsWith(part)) throw error }
    }

    private fun change(id: String, how: (Conversation) -> Conversation) {
        chats.all = chats.all.map { if (it.id == id) how(it) else it }
    }

    private fun looksFor(words: String) = page.onNode(hasSetTextAction() and hasText("Search friends and clubs")).performTextInput(words)
    private fun writes() {
        button("New message").press()
        appears("Search your friends")
    }

    // The list

    @Test fun `what whoever you blocked said last in a club isn't there, and doesn't read as nothing said`() {
        show()
        appears("Leo Park: I will, like last time")
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("chats")) held.await() }
        later { store.block(service.somebody("leo")) }
        goes("Leo Park: I will, like last time")
        assertTrue(has(hasText("Tidewater")))
        assertFalse(has(hasText("No messages yet")))
        held.complete(Unit)
    }

    private fun theButtonIsOneLine() {
        show()
        appears("New message")
        page.onNodeWithText("New message", useUnmergedTree = true).getUnclippedBoundsInRoot().let { assertTrue("${it.width} x ${it.height}", it.width > it.height * 2) }
    }

    @Test fun `the button for a new message has room for its words`() = theButtonIsOneLine()

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `also with large text on a small phone`() = theButtonIsOneLine()

    @Test fun `each chat says who it's with, what was said last, how long ago and how much is new`() {
        show()
        appears("Ana Reyes")
        page.onNode(isHeading() and hasText("Messages")).assertExists()
        val ana = row("Ana Reyes")
        assertTrue(ana.fetchSemanticsNode().let { hasText("Yes, at the usual place").matches(it) && hasContentDescription("6 minutes ago").matches(it) && hasContentDescription("1 new").matches(it) })
        val tide = row("Tidewater")
        assertTrue(tide.fetchSemanticsNode().let { hasText("Leo Park: I will, like last time").matches(it) && hasContentDescription("30 minutes ago").matches(it) && hasContentDescription("2 new").matches(it) })
        assertTrue("the newest first", ana.getUnclippedBoundsInRoot().top < tide.getUnclippedBoundsInRoot().top)
        page.everyTargetIsBigEnough()
        ana.press()
        tide.press()
        assertEquals(listOf("chat chat-ana", "chat chat-tide"), opened)
    }

    @Test fun `a muted one says so, and not that something is new`() {
        change("chat-tide") { it.copy(muted = true) }
        show()
        appears("Tidewater")
        assertTrue(hasText("Muted").matches(row("Tidewater").fetchSemanticsNode()))
        assertFalse(has(hasContentDescription("2 new")))
        assertTrue(has(hasContentDescription("1 new")))
    }

    @Test fun `others' swear words are covered as you have it set`() {
        chats.said += "chat-ana" to listOf(ChatMessage("a-9", before(6), author = service.somebody("ana"), body = "What the shit"))
        covers = true
        show()
        appears("What the s")
        assertFalse(has(says("What the shit")))
    }

    @Test fun `that there are none is said only once it was asked`() {
        chats.all = emptyList()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("chats")) answer.await() }
        show()
        appears("Loading your messages")
        assertFalse(has(hasText("No messages yet")))
        answer.complete(Unit)
        appears("No messages yet")
        appears("Write to a friend, or join a club and its chat shows up here.")
        assertFalse("there's nothing to look through", has(hasSetTextAction()))
        button("Message a friend").press()
        appears("Search your friends")
    }

    @Test fun `that there are none isn't said again once it can't be asked`() {
        chats.all = emptyList()
        show()
        appears("No messages yet")
        fails("chats", offline)
        later { messages.load() }
        appears("These may be out of date. You're not connected.")
        assertFalse(has(hasText("No messages yet")))
    }

    @Test fun `when they can't be asked it says so, and asks again`() {
        fails("chats")
        show()
        appears("Couldn't load your messages.")
        assertFalse(has(hasText("No messages yet")))
        service.before = {}
        button("Try again").press()
        appears("Ana Reyes")
    }

    @Test fun `without a connection last time's are there, and it says they may be old`() {
        runBlocking { messages.load() }
        fails("", offline)
        show()
        appears("These may be out of date. You're not connected.")
        appears("Ana Reyes")
    }

    @Test fun `what's said while it shows comes in by itself`() {
        show()
        appears("Ana Reyes")
        until { chats.listening == 1 }
        later { chats.says("chat-ana", "Or the other one?") }
        appears("Or the other one?")
        until { waitsCounted > 0 }
    }

    @Test fun `somebody you block is gone`() {
        show()
        appears("Ana Reyes")
        later { store.block(service.somebody("ana")) }
        goes("Ana Reyes")
        appears("Tidewater")
    }

    @Test fun `more of them come when you ask`() {
        val more = (1..40).map { Conversation("old-$it", ChatKind.Friends, before(60L + it), friend = Person("p$it", "p$it", "Reader $it")) }
        chats.all += more
        chats.said += more.associate { it.id to listOf(ChatMessage("m-${it.id}", it.at, author = it.friend, body = "Hi")) }
        show()
        appears("Ana Reyes")
        nowhere(hasText("Reader 40"))
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("chats")) answer.await() }
        to("Show more").press()
        appears("Loading…")
        answer.complete(Unit)
        to("Reader 40")
        nowhere(hasText("Show more"))
    }

    // Looking for one

    @Test fun `one is looked for by name`() {
        show()
        appears("Ana Reyes")
        looksFor("tide")
        goes("Ana Reyes")
        appears("Tidewater")
        page.onNode(hasSetTextAction()).performTextClearance()
        appears("Ana Reyes")
    }

    @Test fun `nobody by that name leads to your friends`() {
        show()
        appears("Ana Reyes")
        looksFor("zelda")
        appears("Nobody by that name")
        appears("You haven't written with them yet.")
        page.onAllNodes(hasClickAction() and hasText("New message")).assertCountEquals(2)
        page.onNode(hasSetTextAction()).performTextClearance()
        goes("Nobody by that name")
    }

    @Test fun `what can't be looked for says so`() {
        show()
        appears("Ana Reyes")
        fails("chats", offline)
        looksFor("zelda")
        appears("You're not connected. Connect to see your messages.")
        assertFalse(has(hasText("Nobody by that name")) || has(hasText("Ana Reyes")))
        service.before = {}
        button("Try again").press()
        appears("Nobody by that name")
    }

    // What's new

    @Test fun `the switch says how many chats have something new`() {
        badges = Badges(messages = 2)
        show()
        appears("Ana Reyes")
        assertTrue(has(isSelectable() and hasContentDescription("Messages, 2 new")))
    }

    @Test fun `one that was read isn't new`() {
        show()
        appears("1 new")
        later { messages.told(chats.all.first().copy(unread = 0)) }
        goes("1 new")
        appears("2 new")
    }

    // A new message

    @Test fun `you pick the friend to write to, by their name`() {
        show()
        appears("Ana Reyes")
        writes()
        val names = listOf("Ana Reyes", "Leo Park").map { page.onNode(dialogRow(it)).getUnclippedBoundsInRoot().top }
        assertEquals(names.sorted(), names)
        page.everyTargetIsBigEnough()
        page.onNode(dialogRow("Leo Park")).press()
        goes("Search your friends")
        assertEquals(listOf("write to leo"), opened)
    }

    @Test fun `friends are looked for from two letters on`() {
        show()
        appears("Ana Reyes")
        writes()
        val box = page.onNode(hasSetTextAction() and hasText("Search your friends"))
        box.performTextInput("l")
        assertTrue(has(dialogRow("Ana Reyes")))
        box.performTextInput("e")
        until { !has(dialogRow("Ana Reyes")) }
        assertTrue(has(dialogRow("Leo Park")))
        box.performTextInput("x")
        appears("None of your friends match that.")
    }

    @Test fun `without friends it leads to finding some`() {
        service.friendIds = emptyList()
        show()
        appears("Tidewater")
        button("New message").press()
        appears("No friends to write to yet")
        appears("You can message people once you're friends.")
        button("Find friends").press()
        until { part == SocialPart.Friends }
        goes("No friends to write to yet")
    }

    @Test fun `friends who can't be asked aren't none`() {
        fails("friendships")
        show()
        appears("Couldn't load your messages.")
        button("New message").press()
        appears("Couldn't load your friends.")
        assertFalse(has(hasText("No friends to write to yet")))
        called("Close").press()
        goes("Couldn't load your friends.")
    }

    // Small and large

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `on a small phone with large text it's all there`() {
        change("chat-tide") { it.copy(muted = true) }
        show()
        appears("Messages")
        for (words in listOf("New message", "Ana Reyes", "Yes, at the usual place", "1 new", "Muted")) to(words)
        page.everyTargetIsBigEnough()
    }

    private fun dialogRow(name: String) = hasClickAction() and hasText(name) and hasAnyAncestor(isDialog())
}
