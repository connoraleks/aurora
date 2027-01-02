package live.bookworms.app.messages

import android.content.ClipboardManager
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.test.espresso.Espresso
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NOON
import live.bookworms.rules.ChatMessage
import live.bookworms.rules.ChatState
import live.bookworms.rules.ChatWriting
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** What you can do with a message, and with a chat. */
class MessageMenuTest : OnChat() {
    private fun message(words: String) = page.onNode(hasText(words) and hasClickAction())

    /** What the menu of the one that says [words] offers. */
    private fun menu(words: String): List<String> {
        message(words).press()
        return offered()
    }

    private fun offered(): List<String> {
        until { has(hasAnyAncestor(isPopup()) and hasText("Copy") or hasText("Mute") or hasText("Unmute")) }
        return page.onAllNodes(hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNodes().flatMap { node -> node.config.getOrElseNullable(SemanticsProperties.Text) { null }.orEmpty().map { it.text } }
    }

    private fun closeMenu() {
        Espresso.pressBackUnconditionally()
        until { !has(isPopup()) }
    }

    private val reactions = listOf("Love", "Laugh", "Same", "Wow")

    @Test fun `what somebody says can be answered, covered and reported`() {
        show()
        appears("Yes, at the usual place")
        assertEquals(reactions + listOf("Reply", "Copy", "Mark as a spoiler", "Report"), menu("Yes, at the usual place"))
        appears("Sent ")
        page.everyTargetIsBigEnough()
    }

    @Test fun `what you said can be changed and deleted`() {
        show()
        appears("Coffee on Thursday?")
        assertEquals(reactions + listOf("Reply", "Copy", "Edit", "Mark as a spoiler", "Delete"), menu("Coffee on Thursday?"))
        closeMenu()
        assertEquals(reactions + listOf("Reply", "Copy", "Edit", "Uncover for everyone", "Delete"), menu("Last night. The harbor scene!"))
    }

    @Test fun `who runs the club can hide what others said, and take off a cover somebody put on`() {
        show("chat-tide")
        appears("I will, like last time")
        assertEquals(reactions + listOf("Reply", "Copy", "Mark as a spoiler", "Hide from the club", "Report"), menu("I will, like last time"))
        pick("Hide from the club")
        appears("Hidden from the club")
        assertEquals("hide t-4 true", service.asked.last { it.startsWith("hide") })
        assertEquals(reactions + listOf("Reply", "Copy", "Unhide", "Report"), menu("I will, like last time"))
        pick("Unhide")
        goes("Hidden from the club")
        menu("I will, like last time")
        pick("Mark as a spoiler")
        until { asked("cover t-4 $SALT_ID").size == 1 }
        appears("The Salt Road · 41%")
        assertTrue("Uncover for everyone" in menu("I will, like last time"))
        pick("Uncover for everyone")
        until { asked("uncover t-4").size == 1 }
    }

    @Test fun `a member can't`() {
        chat("chat-tide") { it.copy(club = it.club!!.copy(role = ClubRole.Member)) }
        chats.said += "chat-tide" to listOf(line(1, 2), line(2, 2, words = "Covered by another").copy(book = SALT_BOOK, percent = 12.0, coveredByOther = true))
        show("chat-tide")
        appears("Line 1")
        assertEquals(reactions + listOf("Reply", "Copy", "Mark as a spoiler", "Report"), menu("Line 1"))
        closeMenu()
        assertEquals(reactions + listOf("Reply", "Copy", "Report"), menu("Covered by another"))
    }

    @Test fun `a cover somebody put on their own words stays, also for who runs the club`() {
        chats.said += "chat-tide" to listOf(line(1, 2).copy(book = SALT_BOOK, percent = 12.0))
        show("chat-tide")
        appears("Line 1")
        assertEquals(reactions + listOf("Reply", "Copy", "Hide from the club", "Report"), menu("Line 1"))
    }

    @Test fun `what an admin hid of yours can't be changed`() {
        chats.said += "chat-tide" to listOf(ChatMessage("t-9", "$NOON", author = chats.said.getValue("chat-tide")[1].author, body = "Well", hidden = true))
        show("chat-tide")
        appears("Well")
        assertEquals(reactions + listOf("Reply", "Copy", "Delete"), menu("Well"))
    }

    @Test fun `where you can't write, nothing can be answered`() {
        chat { it.copy(writing = ChatWriting.NotFriends) }
        show()
        appears("Yes, at the usual place")
        assertEquals(listOf("Copy", "Mark as a spoiler", "Report"), menu("Yes, at the usual place"))
    }

    @Test fun `what can't be read has no menu`() {
        ana(line(1, 2).copy(state = ChatState.Deleted, body = null), line(2, 2).copy(state = ChatState.Covered, body = null, book = SALT_BOOK, percent = 80.0))
        show()
        appears("Message deleted")
        assertFalse(has(hasClickAction() and hasText("Message deleted")))
        assertFalse(has(hasClickAction() and hasText("About The Salt Road", substring = true)))
    }

    @Test fun `with more than one book it asks which it spoils`() {
        show()
        appears("Yes, at the usual place")
        menu("Yes, at the usual place")
        pick("Mark as a spoiler")
        appears("Which book does it spoil?")
        pick("The Kite Maker")
        until { asked("cover").singleOrNull() == "cover a-4 $KITE_ID" }
    }

    @Test fun `a finger that stays opens it too`() {
        show()
        appears("Yes, at the usual place")
        message("Yes, at the usual place").performTouchInput { down(center) }
        page.mainClock.advanceTimeBy(1_000)
        assertTrue("Reply" in offered())
    }

    @Test fun `a reaction is given and taken back from it`() {
        show()
        appears("Yes, at the usual place")
        menu("Yes, at the usual place")
        pick("Wow")
        appears("Wow 1")
        until { asked("react") == listOf("react a-4 wow true") }
        menu("Yes, at the usual place")
        pick("Wow")
        goes("Wow 1")
        until { asked("react").last() == "react a-4 wow false" }
    }

    @Test fun `Reply takes you to the box, with what it answers over it`() {
        show()
        appears("Yes, at the usual place")
        menu("Yes, at the usual place")
        pick("Reply")
        appears("Replying to Ana Reyes")
        until { runCatching { box.assertIsFocused() }.isSuccess }
        box.performTextInput("Good")
        called("Send").press()
        until { asked("send").singleOrNull()?.endsWith("[Good] a-4 null") == true }
    }

    @Test fun `Copy takes the words as they're shown`() {
        show()
        appears("Yes, at the usual place")
        menu("Yes, at the usual place")
        pick("Copy")
        page.waitForIdle()
        assertEquals("Yes, at the usual place", page.activity.getSystemService(ClipboardManager::class.java).primaryClip!!.getItemAt(0).text.toString())
    }

    @Test fun `TalkBack has the same without the menu`() {
        show()
        appears("Yes, at the usual place")
        val actions = message("Yes, at the usual place").fetchSemanticsNode().config[SemanticsActions.CustomActions]
        assertEquals(listOf("Reply", "Copy", "Report"), actions.map { it.label })
        page.runOnUiThread { actions.first().action() }
        appears("Replying to Ana Reyes")
    }

    private val field get() = page.onNode(hasSetTextAction() and hasAnyAncestor(isDialog()))

    private fun edits() {
        show()
        appears("Coffee on Thursday?")
        menu("Coffee on Thursday?")
        pick("Edit")
        appears("Edit message")
    }

    @Test fun `an edit is saved, and says so`() {
        edits()
        field.performTextReplacement("Coffee on Friday?")
        button("Save").press()
        goes("Edit message")
        assertEquals("edit a-3 [Coffee on Friday?]", service.asked.last { it.startsWith("edit") })
        appears("Coffee on Friday?")
        appears("Edited")
    }

    @Test fun `an edit that fails keeps what you wrote, and leaving asks`() {
        edits()
        fails("edit")
        field.performTextReplacement("Coffee on Friday?")
        button("Save").press()
        appears("Couldn't save that edit. Try again.")
        page.onNode(hasSetTextAction() and hasText("Coffee on Friday?")).assertExists()
        called("Cancel").press()
        page.waitForIdle()
        assertTrue("it asks first", has(hasText("Coffee on Friday?") and hasSetTextAction()))
        assertTrue(has(hasText("Keep editing") or hasText("Keep writing")))
    }

    @Test fun `an edit that's too long or empty can't be saved`() {
        edits()
        field.performTextReplacement("a".repeat(2_001))
        appears("2,001 / 2,000")
        button("Save").assertIsNotEnabled()
        field.performTextReplacement("  ")
        page.waitForIdle()
        button("Save").assertIsNotEnabled()
    }

    private fun deletes() {
        show()
        appears("Coffee on Thursday?")
        menu("Coffee on Thursday?")
        pick("Delete")
        appears("Delete your message?")
        appears("It goes for everyone.")
    }

    @Test fun `a delete asks first`() {
        deletes()
        dialog("Cancel").press()
        goes("Delete your message?")
        assertEquals(emptyList<String>(), asked("delete"))
        menu("Coffee on Thursday?")
        pick("Delete")
        appears("Delete your message?")
        dialog("Delete").press()
        appears("Message deleted")
        assertFalse(has(hasText("Coffee on Thursday?")))
    }

    @Test fun `a delete that fails says so`() {
        deletes()
        fails("delete")
        dialog("Delete").press()
        appears("Couldn't delete that message.")
        assertTrue(has(hasText("Coffee on Thursday?")))
    }

    @Test fun `a report says who sees it`() {
        show()
        appears("Yes, at the usual place")
        menu("Yes, at the usual place")
        pick("Report")
        appears("Report message")
        appears("The Book Worms team will see this message and up to five before it.")
        button("Harassment or bullying").press()
        button("Send report").press()
        appears("Reported. Thanks.")
        assertTrue(asked("reportMessage a-4").size == 1)
    }

    @Test fun `a book without words has a button for its menu`() {
        ana(line(1, 1, words = "https://bookworms.live/books/$KITE_ID"))
        show()
        appears("The Kite Maker")
        called("More about this message").press()
        assertTrue("Reply" in offered())
    }

    @Test fun `how it began says where all this is`() {
        show()
        appears("Tap a message to react, reply or report it.")
    }

    // The chat itself

    @Test fun `a friend's can be muted, and leads to them`() {
        show()
        appears("Yes, at the usual place")
        called("More").press()
        assertEquals(listOf("View profile", "Mute", "Block"), offered())
        pick("View profile")
        assertEquals(listOf("person ana_reads"), opened)
        called("More").press()
        pick("Mute")
        until { asked("mute") == listOf("mute chat-ana true") }
        appears("Muted")
        called("More").press()
        assertTrue("Unmute" in offered())
    }

    @Test fun `a club's leads to the club, and blocks nobody`() {
        show("chat-tide")
        appears("I will, like last time")
        called("More").press()
        assertEquals(listOf("Open the club", "Mute"), offered())
        pick("Open the club")
        assertEquals(listOf("club tide"), opened)
    }

    @Test fun `blocking asks first, and closes the chat`() {
        show()
        appears("Yes, at the usual place")
        called("More").press()
        pick("Block")
        appears("Block Ana Reyes?")
        appears("You won't see each other anywhere in Book Worms, and any friendship ends. They aren't told.")
        dialog("Block").press()
        until { opened == listOf("back") }
        assertTrue("ana" in service.blockedIds)
    }

    @Test fun `a block that fails leaves it open`() {
        show()
        appears("Yes, at the usual place")
        fails("block ")
        called("More").press()
        pick("Block")
        dialog("Block").press()
        appears("That didn't save.")
        assertEquals(emptyList<String>(), opened)
        dialog("OK").press()
        appears("Yes, at the usual place")
    }

    @Test fun `what you were doing is there after a turn`() {
        edits()
        field.performTextReplacement("Coffee on Friday?")
        page.waitForIdle()
        turn.emulateSavedInstanceStateRestore()
        appears("Edit message")
        until { has(hasSetTextAction() and hasText("Coffee on Friday?")) }
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f) fun `on a small phone with large text all of it can be hit`() {
        show()
        appears("Yes, at the usual place")
        menu("Yes, at the usual place")
        page.everyTargetIsBigEnough()
    }
}

