package live.bookworms.app.messages

import androidx.compose.ui.input.key.Key
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.text.TextLayoutResult
import live.bookworms.app.design.everyTargetIsBigEnough
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import org.robolectric.annotation.Config

/** The box you write in. */
class ComposerTest : OnChat() {
    private val typed get() = box.fetchSemanticsNode().config.getOrNull(SemanticsProperties.EditableText)?.text
    private fun sent() = asked("send").map { it.substringAfter('[').replace("]", "") }
    private val books get() = called("Say which book this is about")

    private fun ready() {
        show()
        appears("Message Ana Reyes")
    }

    @Test fun `the arrow comes with the first letter, and the box is empty after it`() {
        ready()
        assertFalse(has(hasContentDescription("Send")))
        box.performTextInput("  ")
        assertFalse("nothing to send", has(hasContentDescription("Send")))
        box.performTextInput("Thursday then ")
        called("Send").press()
        until { sent() == listOf("Thursday then null null") }
        assertEquals("", typed)
        page.waitForIdle()
        page.onNode(hasText("Thursday then")).assertExists()
    }

    @Test fun `a book is picked by how far you are in it, and stays picked`() {
        ready()
        books.press()
        page.onNode(hasText("Which book is this about?")).assertExists()
        page.onNode(hasAnyAncestor(isPopup()) and hasText("The Kite Maker") and hasText("Not started")).assertExists()
        page.onNode(hasAnyAncestor(isPopup()) and hasClickAction() and hasText("The Salt Road") and hasText("You're at 41%")).press()
        appears("About The Salt Road")
        appears("Covered for anyone who hasn't reached 41%")
        for (words in listOf("The lighthouse!", "And the letter")) {
            box.performTextInput(words)
            called("Send").press()
            until { sent().last() == "$words null $SALT_ID" }
        }
        called("About The Salt Road. Change the book").press()
        pick("Not about a book")
        goes("Covered for anyone")
        box.performTextInput("Coffee?")
        called("Send").press()
        until { sent().last() == "Coffee? null null" }
    }

    @Test fun `the book can be taken off its line`() {
        ready()
        books.press()
        page.onNode(hasAnyAncestor(isPopup()) and hasClickAction() and hasText("The Kite Maker")).press()
        appears("Covered for anyone who doesn't have it")
        called("Not about The Kite Maker").press()
        goes("Covered for anyone")
    }

    @Test fun `a book that can't be picked anymore isn't`() {
        ready()
        books.press()
        page.onNode(hasAnyAncestor(isPopup()) and hasClickAction() and hasText("The Kite Maker")).press()
        appears("Covered for anyone")
        chat { one -> one.copy(books = one.books.take(1)) }
        later { model().load() }
        goes("Covered for anyone")
        box.performTextInput("Hello")
        called("Send").press()
        until { sent() == listOf("Hello null null") }
    }

    @Test fun `without a book there's no button for one`() {
        chat { it.copy(books = emptyList()) }
        ready()
        assertFalse(has(hasContentDescription("Say which book this is about")))
    }

    @Test fun `an answer says to whom, and the box is ready for it`() {
        ready()
        page.runOnIdle { model().replyTo = chats.said.getValue("chat-ana").last() }
        appears("Replying to Ana Reyes")
        box.assertIsFocused()
        called("Stop replying").press()
        goes("Replying to")
        page.runOnIdle { model().replyTo = chats.said.getValue("chat-ana").last() }
        box.performTextInput("Good")
        called("Send").press()
        until { sent() == listOf("Good a-4 null") }
        goes("Replying to")
    }

    @Test fun `too much of it is pointed out, never cut`() {
        ready()
        val long = "a".repeat(2_001)
        box.performTextInput(long)
        appears("That's 2,001 characters. This can have 2,000.")
        assertEquals(long, typed)
        called("Send").assertIsNotEnabled()
        box.performTextClearance()
        box.performTextInput("a".repeat(2_000))
        goes("This can have")
        called("Send").press()
        until { sent().size == 1 }
    }

    @Test fun `Return sends from a keyboard of its own, and Shift with it goes on writing`() {
        ready()
        box.performTextInput("One")
        box.performKeyInput {
            keyDown(Key.ShiftLeft)
            pressKey(Key.Enter)
            keyUp(Key.ShiftLeft)
        }
        assertEquals("One\n", typed)
        box.performTextInput("Two")
        box.performKeyInput { pressKey(Key.Enter) }
        until { sent() == listOf("One\nTwo null null") }
    }

    @Test fun `what's written is there after a turn, and after Android closed the app`() {
        ready()
        books.press()
        page.onNode(hasAnyAncestor(isPopup()) and hasClickAction() and hasText("The Salt Road")).press()
        page.runOnIdle { model().replyTo = chats.said.getValue("chat-ana").last() }
        box.performTextInput("Half a thou")
        turn.emulateSavedInstanceStateRestore()
        appears("Message Ana Reyes")
        assertEquals("Half a thou", typed)
        forget()
        turn.emulateSavedInstanceStateRestore()
        appears("Covered for anyone who hasn't reached 41%")
        appears("Replying to Ana Reyes")
        assertEquals("Half a thou", typed)
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `on a small phone with large text all of it has room`() {
        ready()
        books.press()
        page.onNode(hasAnyAncestor(isPopup()) and hasClickAction() and hasText("The Salt Road")).press()
        page.runOnIdle { model().replyTo = chats.said.getValue("chat-ana").last() }
        box.performTextInput("A few words that go on for more than a line of this small phone")
        appears("Replying to")
        page.everyTargetIsBigEnough()
        val lines = mutableListOf<TextLayoutResult>()
        page.onNodeWithText("Covered for anyone who hasn't reached 41%", useUnmergedTree = true).performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(lines) }
        assertFalse("who it's covered for ends in dots", lines.single().run { isLineEllipsized(lineCount - 1) })
        called("Send").press()
        until { sent().size == 1 }
    }
}
