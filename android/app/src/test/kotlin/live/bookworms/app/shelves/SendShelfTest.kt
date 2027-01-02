package live.bookworms.app.shelves

import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performTextInput
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ShelfAudience
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Sending your shelf to one friend, as a message. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class SendShelfTest : OnShelf() {
    private val words = "My shelf \"Rainy days\": https://bookworms.live/shelves/rainy"
    private val sent = "Sent. Open chat"

    private fun sending() {
        open("rainy")
        appears("Your shelf")
        button("Send to one friend").press()
        appears("Send to a friend")
    }

    private fun send(name: String) = called("Send to $name").press()
    private fun said(chat: String) = service.chats.said[chat].orEmpty().map { it.body }
    private fun ids() = asked("send ").map { it.split(" ")[2] }

    @Test fun `each friend has a button, and who has it leads to your chat`() {
        sending()
        appears("Ana Reyes")
        assertTrue(has(hasText("@ana_reads")))
        page.everyTargetIsBigEnough()
        send("Leo Park")
        appears(sent)
        assertEquals(listOf<String?>(words), said("chat-leo"))
        assertTrue("the others can have it too", has(hasContentDescription("Send to Ana Reyes")))
        assertFalse(has(hasContentDescription("Send to Leo Park")))
        button(sent).press()
        goes("Send to a friend")
        assertEquals(listOf("chat chat-leo"), opened)
    }

    @Test fun `they're looked for by name`() {
        sending()
        appears("Ana Reyes")
        page.onNode(hasSetTextAction() and hasText("Search your friends")).performTextInput("leo")
        goes("Ana Reyes")
        assertTrue(has(hasText("Leo Park")))
        page.onNode(hasSetTextAction() and hasText("leo")).performTextInput("nard")
        appears("None of your friends match that.")
    }

    @Test fun `without friends it says where there are some`() {
        service.friendIds = emptyList()
        sending()
        appears("You have no friends here yet")
        assertTrue(has(hasText("Find people in Friends, then send them this shelf.")))
        button("Find friends").press()
        goes("Send to a friend")
        assertEquals(listOf("find people"), opened)
    }

    @Test fun `friends who can't be asked aren't none`() {
        refuses("friendships")
        open("rainy")
        until { service.asked.any { it == "friendships" } }
        appears("Your shelf")
        button("Send to one friend").press()
        appears("Try again")
        assertFalse(has(says("You have no friends here yet")))
    }

    @Test fun `while it's on its way nobody else can be sent it`() {
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("send ")) answer.await() }
        sending()
        appears("Ana Reyes")
        send("Ana Reyes")
        appears("Sending…")
        called("Send to Ana Reyes").assertIsNotEnabled()
        called("Send to Leo Park").assertIsNotEnabled()
        turn.emulateSavedInstanceStateRestore()
        appears("Sending…")
        answer.complete(Unit)
        appears(sent)
        assertEquals(1, asked("send ").size)
    }

    @Test fun `a lost answer doesn't send it twice, however often you try`() {
        loses("send ")
        sending()
        appears("Ana Reyes")
        send("Ana Reyes")
        appears("Couldn't send it.")
        dialog("OK").press()
        service.after = {}
        send("Ana Reyes")
        appears(sent)
        assertEquals("the same message each time", 1, ids().toSet().size)
        assertEquals(listOf<String?>(words), said("chat-ana").filter { it == words })
    }

    @Test fun `it's still the same message after the shelf was closed in between`() {
        loses("send ")
        val shelf = model("rainy")
        runBlocking { shelf.load() }
        for (at in 1..2) {
            val sending = SendingShelf(shelf)
            page.runOnIdle { sending.send(service.somebody("ana")) }
            until { asked("send ").size >= 2 * at - 1 && sending.answer != null }
        }
        assertEquals(1, ids().toSet().size)
    }

    @Test fun `each friend's is its own, and once it's there it can be sent again`() {
        sending()
        appears("Ana Reyes")
        send("Ana Reyes")
        appears(sent)
        send("Leo Park")
        until { said("chat-leo") == listOf<String?>(words) }
        page.waitForIdle()
        called("Close").press()
        goes("Send to a friend")
        button("Send to one friend").press()
        appears("Ana Reyes")
        assertFalse(has(hasText(sent)))
        send("Ana Reyes")
        appears(sent)
        assertEquals(3, ids().toSet().size)
    }

    @Test fun `it says why it couldn't be sent`() {
        sending()
        appears("Ana Reyes")
        for ((asked, error, says) in listOf(
            Triple("chatWith", BackendError(403, "42501", "no"), "You can only message friends."),
            Triple("send ", BackendError(403, "42501", "no"), "They may have messages turned off."),
            Triple("send ", BackendError(400, "54000", "slow down"), "That's a lot of messages at once."),
            Triple("send ", BackendError(500, "XX000", "no"), "Couldn't send it."),
            Triple("chatWith", BackendError(null, "offline", ""), "You're offline"),
        )) {
            refuses(asked, error)
            send("Ana Reyes")
            appears(says)
            dialog("OK").press()
            page.waitForIdle()
        }
        assertFalse(has(hasText(sent)))
    }

    @Test fun `one that only you see can't be sent`() {
        open("rainy")
        appears("Send to one friend")
        becomes("rainy") { it.copy(audience = ShelfAudience.Private) }
        service.mine = service.mine.map { if (it.id == "rainy") it.copy(audience = "private") else it }
        runBlocking { model("rainy").load() }
        appears("Only you can open this shelf, so there is nothing to share yet.")
        assertFalse(has(hasText("Send to one friend")))
        var chat: String? = null
        assertEquals(Outcome.Failed("A shelf only you can see can't be sent."), runBlocking { model("rainy").sendTo(service.somebody("ana"), "c-1") { chat = it } })
        assertEquals(null, chat)
        assertEquals(emptyList<String>(), asked("send "))
    }
}
