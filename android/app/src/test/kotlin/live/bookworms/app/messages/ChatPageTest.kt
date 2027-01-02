package live.bookworms.app.messages

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performFirstLinkClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.lifecycle.Lifecycle
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.before
import live.bookworms.rules.ChatEvent
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatReply
import live.bookworms.rules.ChatRows
import live.bookworms.rules.ChatState
import live.bookworms.rules.ChatWriting
import live.bookworms.rules.LoadedChat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** What was said, and where you are in it. */
class ChatPageTest : OnChat() {
    private val list get() = page.onNode(hasScrollToNodeAction())
    private fun shown(words: String) = page.onNode(hasText(words)).assertIsDisplayed()
    private fun there(words: String) = has(hasText(words))
    private fun topOf(words: String) = page.onNode(hasText(words)).fetchSemanticsNode().boundsInRoot.top
    private fun at(message: ChatMessage) = ChatRows.time(message.at, ZoneId.systemDefault())

    @Test fun `it opens at the newest`() {
        long(60)
        show()
        appears("Line 60")
        shown("Line 60")
        assertFalse("the first ones are far up", there("Line 15"))
        assertFalse(has(hasText("Latest messages")))
    }

    @Test fun `a short one stands at the foot, by the box`() {
        show()
        appears("Yes, at the usual place")
        val box = box.fetchSemanticsNode().boundsInRoot
        val last = page.onNode(hasText("Yes, at the usual place")).fetchSemanticsNode().boundsInRoot
        assertTrue("$last is right over $box", last.bottom <= box.top && box.top - last.bottom < 150)
    }

    @Test fun `whoever is at the foot goes along with what comes in`() {
        long(60)
        show()
        appears("Line 60")
        hears("Are you there?")
        appears("Are you there?")
        page.waitForIdle()
        shown("Are you there?")
    }

    @Test fun `whoever reads further up stays, and has a way down`() {
        long(60)
        show()
        appears("Line 60")
        list.performScrollToNode(hasText("Line 30"))
        appears("Latest messages")
        val was = topOf("Line 30")
        hears("Are you there?")
        until { asked("messages chat-ana").size > 1 }
        page.waitForIdle()
        assertEquals("nothing moved", was, topOf("Line 30"), 1f)
        button("Latest messages").press()
        appears("Are you there?")
        page.waitForIdle()
        shown("Are you there?")
        assertFalse(has(hasText("Latest messages")))
    }

    @Test fun `earlier ones come in at the top, and what's read stays where it is`() {
        chats.page = 40
        long(90)
        show()
        appears("Line 90")
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("messages chat-ana n-")) held.await() }
        list.performScrollToNode(hasText("Loading…") or hasText("Earlier messages"))
        appears("Loading…")
        button("Loading…").assertIsNotEnabled()
        val was = topOf("Line 52")
        held.complete(Unit)
        goes("Loading…")
        page.waitForIdle()
        assertEquals("nothing moved", was, topOf("Line 52"), 1f)
        assertEquals("only what was scrolled to", 1, asked("messages chat-ana n-").size)
        list.performScrollToNode(hasText("Line 25"))
    }

    @Test fun `earlier ones that couldn't come wait for a tap`() {
        chats.page = 40
        long(90)
        show()
        appears("Line 90")
        fails("messages chat-ana n-")
        list.performScrollToNode(hasText("Loading…") or hasText("Earlier messages"))
        until { asked("messages chat-ana n-").size == 1 }
        appears("Earlier messages")
        page.waitForIdle()
        assertEquals("it doesn't try on by itself", 1, asked("messages chat-ana n-").size)
        service.before = {}
        button("Earlier messages").press()
        until { asked("messages chat-ana n-").size == 2 }
        list.performScrollToNode(hasText("Line 25"))
    }

    @Test fun `how it began stands over the first message, once all of it is here`() {
        show()
        appears("This is the start of your messages with Ana Reyes. Only the two of you can read them.")
    }

    @Test fun `a part of it has no beginning`() {
        chats.page = 3
        chats.said += "chat-ana" to List(60) { line(it + 1, 60) }
        show()
        appears("Line 60")
        assertFalse(there("This is the start"))
        assertFalse(has(says("This is the start")))
    }

    @Test fun `when something was said stands over each stretch, and in what TalkBack hears`() {
        val (first, last) = chats.said.getValue("chat-ana").let { it.first() to it.last() }
        show()
        appears("Did you start it?")
        page.onNode(isHeading() and hasText("Yesterday ${at(first)}")).assertExists()
        page.onNode(hasText("Yes, at the usual place") and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Ana Reyes, ${at(last)}")).assertExists()
        page.onNode(hasText("Coffee on Thursday?") and SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "You, ${at(chats.said.getValue("chat-ana")[2])}")).assertExists()
    }

    @Test fun `with a friend nobody is named, and in a club once for a run`() {
        val leo = service.somebody("leo")
        chats.said += "chat-tide" to listOf(
            ChatMessage("t-5", before(20), author = leo, body = "One"), ChatMessage("t-6", before(19), author = leo, body = "Two"),
            ChatMessage("t-7", before(18), author = null, body = "Three"),
        )
        show("chat-tide")
        appears("Three")
        assertEquals(1, page.onAllNodes(hasText(leo.displayName)).fetchSemanticsNodes().size)
        page.onNode(hasText("Former member")).assertExists()
        button(leo.displayName).press()
        assertEquals(listOf("person ${leo.username}"), opened)
    }

    @Test fun `in a chat of two only its name says who it is`() {
        show()
        appears("Yes, at the usual place")
        assertEquals("over the page, not on each message", 1, page.onAllNodes(hasText("Ana Reyes")).fetchSemanticsNodes().size)
    }

    @Test fun `what's ahead of you is covered, and can be seen all the same where that's allowed`() {
        show("chat-tide")
        appears("About The Salt Road. Opens when you reach 72%.")
        assertFalse(has(hasText("Show anyway")))
        chats.said += "chat-tide" to chats.said.getValue("chat-tide").map { if (it.id == "t-3") it.copy(canReveal = true) else it }
        later { model("chat-tide").load() }
        appears("Show anyway")
        button("Show anyway").press()
        appears("What was under it")
        assertEquals(listOf("reveal t-3"), asked("reveal"))
    }

    @Test fun `what was deleted or taken down leaves its place`() {
        ana(line(1, 3).copy(state = ChatState.Deleted, body = null), line(2, 3).copy(state = ChatState.Hidden, body = null), line(3, 3).copy(editedAt = before(1)))
        show()
        appears("Message deleted")
        appears("Hidden by a club admin")
        appears("Edited")
    }

    @Test fun `one that's hidden from the others says so to who runs the club`() {
        chats.said += "chat-tide" to listOf(line(1, 1, "leo", "Rude words").copy(hidden = true))
        show("chat-tide")
        appears("Rude words")
        appears("Hidden from the club")
    }

    @Test fun `swear words of others are covered, if you have it so`() {
        ana(line(1, 1, words = "Oh shit, the harbor"))
        show()
        appears("the harbor")
        assertFalse(has(says("shit")))
    }

    @Test fun `what it answers stands over it, and a tap goes there`() {
        ana(*Array(60) { line(it + 1, 60) }, ChatMessage("r-1", before(0), author = service.somebody("ana"), body = "That one", reply = ChatReply("n-1020", ChatState.Open, "Ana Reyes", "Line 20")))
        show()
        appears("That one")
        called("In reply to Ana Reyes: Line 20").press()
        until { page.onAllNodes(hasText("Line 20")).fetchSemanticsNodes().isNotEmpty() }
        page.waitForIdle()
        shown("Line 20")
    }

    @Test fun `one that answers something not here can't lead there`() {
        ana(line(1, 2).copy(reply = ChatReply("gone", ChatState.Deleted, null, null)), line(2, 2))
        show()
        appears("Message deleted")
        assertFalse(has(hasClickAction() and hasContentDescription("In reply to", substring = true)))
    }

    @Test fun `the book it's about opens its page`() {
        show()
        appears("The Salt Road · 12%")
        button("The Salt Road · 12%").press()
        assertEquals(listOf("book $SALT_ID"), opened)
    }

    @Test fun `the club's own news leads to its place`() {
        val club = "c1000000-0000-4000-8000-000000000001"
        chat("chat-tide") { it.copy(club = it.club!!.copy(id = club)) }
        chats.said += "chat-tide" to listOf(ChatMessage("e-1", before(5), kind = "event", author = service.somebody("leo"), event = ChatEvent("poll", "Snacks?")), ChatMessage("e-2", before(4), kind = "event", author = service.somebody("leo"), event = ChatEvent("somethingNew")))
        show("chat-tide")
        appears("started a poll: Snacks?")
        page.onNode(hasClickAction() and hasText("started a poll: Snacks?", substring = true)).press()
        assertEquals(1, opened.size)
        assertTrue(opened.single(), club in opened.single())
        appears("News from the club")
        assertFalse(has(hasClickAction() and hasText("News from the club")))
    }

    @Test fun `a book shared by its link shows as the book, with where it stands in your library`() {
        ana(line(1, 2, words = "Try this https://bookworms.live/books/$SALT_ID"), line(2, 2, words = "https://bookworms.live/books/$KITE_ID"))
        show()
        appears("Try this")
        appears("Ines Duarte")
        appears("41%")
        appears("The Kite Maker")
        assertFalse("the address itself is gone", has(says("bookworms.live")))
        page.onNode(hasClickAction() and hasText("The Kite Maker")).press()
        assertEquals(listOf("book $KITE_ID"), opened)
    }

    @Test fun `a book that isn't there stays a link, and a link leads out`() {
        val lost = "https://bookworms.live/books/5a170000-0000-4000-8000-00000000000f"
        ana(line(1, 2, words = "See $lost"), line(2, 2, words = "and https://example.org/tides."))
        show()
        appears("See $lost")
        page.onNode(hasText("example.org", substring = true)).performFirstLinkClick()
        assertEquals(listOf("link https://example.org/tides"), opened)
    }

    @Test fun `reactions can be given and taken back`() {
        show()
        appears("Love 1")
        button("Love 1").press()
        appears("Love 2")
        until { asked("react") == listOf("react a-2 love true") }
        button("Love 2").press()
        appears("Love 1")
    }

    @Test fun `yours shows at once, and says when it couldn't go`() {
        show()
        writes("On my way")
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("send")) held.await() }
        called("Send").press()
        appears("Sending…")
        shown("On my way")
        service.before = { if (it.startsWith("send")) throw lost }
        held.completeExceptionally(lost)
        appears("Not sent. You're not connected.")
        service.before = {}
        button("Try again").press()
        goes("Not sent.")
        until { !there("Sending…") }
        shown("On my way")
        assertEquals("under one id", 1, asked("send").map { it.split(" ")[2] }.distinct().size)
    }

    @Test fun `one that couldn't go can be taken back`() {
        show()
        writes("Never mind")
        fails("send")
        called("Send").press()
        appears("Not sent. Try again.")
        button("Remove").press()
        goes("Never mind")
    }

    @Test fun `who it's with leads to them`() {
        show()
        appears("Yes, at the usual place")
        page.onNode(isHeading() and hasText("Ana Reyes")).press()
        assertEquals(listOf("person ana_reads"), opened)
    }

    @Test fun `a club's leads to the club, and says what it reads`() {
        show("chat-tide")
        appears("I will, like last time")
        page.onNode(isHeading() and hasText("Tidewater") and hasText("4 members · Reading The Salt Road")).press()
        assertEquals(listOf("club tide"), opened)
    }

    @Test fun `it's read once it was in front of you`() {
        show()
        appears("Yes, at the usual place")
        until { asked("read ") == listOf("read chat-ana") }
        until { told == 1 }
        hears("One more")
        until { asked("read ").size == 2 }
    }

    @Test fun `one shown as it was last time is read once it was asked for`() {
        show()
        until { asked("read ").size == 1 }
        runBlocking { copies.write(ME, ChatModel.copyOf("chat-ana"), ChatCopy.serializer(), ChatCopy(chats.all.first { it.id == "chat-ana" }.copy(unread = 1), LoadedChat(chats.said.getValue("chat-ana")))) }
        service.asked.clear()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("messages")) held.await() }
        forget()
        turn.emulateSavedInstanceStateRestore()
        appears("Yes, at the usual place")
        page.waitForIdle()
        assertEquals(emptyList<String>(), asked("read "))
        held.complete(Unit)
        until { asked("read ").size == 1 }
    }

    @Test fun `nothing is read or heard while the app is behind another`() {
        show()
        appears("Yes, at the usual place")
        until { chats.listening == 1 && asked("read ").size == 1 }
        page.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        until { chats.listening == 0 }
        chats.put("chat-ana", line(1, 1, words = "While you were away"))
        assertEquals(1, asked("read ").size)
        page.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        appears("While you were away")
        until { asked("read ").size == 2 }
    }

    @Test fun `one that isn't open to you`() {
        chats.all = emptyList()
        show()
        appears("This chat isn't open to you anymore.")
        assertFalse(has(hasText("Yes, at the usual place")))
        called("Back").press()
        assertEquals(listOf("back"), opened)
    }

    @Test fun `who is blocked meanwhile goes with their words`() {
        show()
        appears("Yes, at the usual place")
        later { store.block(service.somebody("ana")) }
        appears("This chat isn't open to you anymore.")
        assertFalse(has(hasText("Yes, at the usual place")))
    }

    @Test fun `it couldn't be asked, and can be again`() {
        fails("messages")
        show()
        appears("Couldn't load your messages.")
        service.before = {}
        button("Try again").press()
        appears("Yes, at the usual place")
    }

    @Test fun `without a connection it shows what was last seen, and says so`() {
        later { model().load() }
        show()
        appears("Yes, at the usual place")
        service.before = { throw lost }
        later { model().load() }
        appears("These may be out of date. You're not connected.")
        shown("Yes, at the usual place")
    }

    @Test fun `where you can't write it says why`() {
        for ((writing, words) in listOf(ChatWriting.NotFriends to "You and Ana Reyes aren't friends on Book Worms, so you can't message each other.", ChatWriting.OffThem to "Ana Reyes isn't taking messages right now.", ChatWriting.OffMe to "You turned messages off in Settings.")) {
            chat { it.copy(writing = writing) }
            if (writing == ChatWriting.NotFriends) show() else later { model().load() }
            appears(words)
            assertFalse(has(hasText("Message Ana Reyes")))
            assertEquals(writing == ChatWriting.OffMe, has(hasText("Open Settings")))
        }
        button("Love 1").assertIsNotEnabled()
        button("Open Settings").press()
        assertEquals(listOf("settings"), opened)
    }

    @Test fun `a swipe to the left shows when each was sent`() {
        show()
        appears("Yes, at the usual place")
        val time = at(chats.said.getValue("chat-ana").last())
        page.onNode(hasText(time), useUnmergedTree = true).assertDoesNotExist()
        list.performTouchInput { down(center); repeat(5) { moveBy(androidx.compose.ui.geometry.Offset(-60f, 0f)) } }
        page.onNode(hasText(time), useUnmergedTree = true).assertIsDisplayed()
        list.performTouchInput { up() }
        page.waitForIdle()
        page.onNode(hasText(time), useUnmergedTree = true).assertDoesNotExist()
    }

    @Test fun `all of it can be hit`() {
        chats.said += "chat-tide" to chats.said.getValue("chat-tide").map { if (it.id == "t-3") it.copy(canReveal = true) else it } + line(1, 1, "leo", "https://bookworms.live/books/$SALT_ID").copy(book = SALT_BOOK, percent = 12.0)
        show("chat-tide")
        appears("Show anyway")
        page.everyTargetIsBigEnough()
    }

    @Test fun `and with a friend, one waiting to be sent`() {
        show()
        fails("send")
        writes("Hello")
        called("Send").press()
        appears("Not sent. Try again.")
        page.everyTargetIsBigEnough()
    }
}
