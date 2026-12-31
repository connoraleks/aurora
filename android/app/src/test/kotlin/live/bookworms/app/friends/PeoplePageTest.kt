package live.bookworms.app.friends

import android.content.Intent
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import kotlinx.coroutines.awaitCancellation
import live.bookworms.app.design.everyTargetIsBigEnough
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.Shadows.shadowOf

class PeoplePageTest : OnPeople() {
    private val model by lazy { PeopleModel(service) }
    private var me: String? = "sam"
    private var closed = 0

    private fun show(find: Boolean = false) = shows { PeoplePage(store, model, me, doors, find, { time }) { closed++ } }
    private val field get() = page.onNode(hasSetTextAction())
    private fun type(words: String) {
        field.performTextReplacement(words)
        page.waitForIdle()
        page.mainClock.advanceTimeBy(350)
    }

    private fun reach(words: String) = page.onNode(hasScrollToNodeAction()).performScrollToNode(says(words))
    private fun heading(name: String) = page.onNode(isHeading() and hasText(name))

    @Test fun `everybody has a card - suggested, your friends, those you asked, and those you blocked`() {
        show()
        appears("Suggested")
        heading("Suggested").assertIsDisplayed()
        page.onNodeWithText("In Tidewater").assertIsDisplayed()
        heading("Your friends").assertIsDisplayed()
        page.onNodeWithText("Emma · 18 min").assertIsDisplayed()
        page.onNodeWithText("62% through The Salt Road · 2h").assertIsDisplayed()
        reach("Sent")
        page.onNodeWithText("Tom Okafor").assertExists()
        reach("They can't see you and you can't see them. They aren't told.")
        page.onNodeWithText("Zed Moss").assertExists()
        page.everyTargetIsBigEnough()
    }

    @Test fun `a friend leads to their page and their book, and holding them offers both and their guestbook`() {
        show()
        appears("Leo Park")
        page.onNode(hasClickAction() and hasText("Leo Park")).performClick()
        called("Emma").performClick()
        page.onNode(hasClickAction() and hasText("Leo Park")).performSemanticsAction(SemanticsActions.OnLongClick)
        pick("View book")
        page.onNode(hasClickAction() and hasText("Leo Park")).performSemanticsAction(SemanticsActions.OnLongClick)
        pick("Sign guestbook")
        assertEquals(listOf("person leo_reads", "book emma", "book emma", "guestbook leo_reads"), opened)
    }

    @Test fun `opened to find somebody, the cursor is in the box`() {
        show(find = true)
        appears("Suggested")
        field.assertIsFocused()
    }

    @Test fun `opened to see everybody, it isn't`() {
        show()
        appears("Suggested")
        field.assertIsNotFocused()
    }

    @Test fun `your friends come first of what's found, and then more people`() {
        service.people += listOf(reader("parker", "Parker Lane"), reader("mar", "Mar Costa"), reader("arlo", "Arlo Finch"))
        service.youAsked = listOf("mar")
        service.blockedIds = listOf("arlo")
        show()
        appears("Suggested")
        type("ar")
        appears("More people")
        called("Accept Ines Duarte").assertIsDisplayed()
        page.onNodeWithText("Requested").assertIsDisplayed()
        called("Add Parker Lane").assertIsDisplayed()
        page.onNode(isHeading() and hasText("Your friends")).assertIsDisplayed()
        page.onNodeWithText("Leo Park").assertIsDisplayed()
        page.everyTargetIsBigEnough()
        assertFalse("nobody you blocked", has(says("Arlo Finch")))
        assertFalse(has(says("Suggested")))
        type("priya")
        appears("People")
        goes("Your friends")
        button("Add").performClick()
        appears("Requested")
        until { "priya" in service.youAsked }
    }

    @Test fun `an answer to other words never shows`() {
        show()
        appears("Suggested")
        service.before = { if (it == "findPeople tom") awaitCancellation() }
        type("tom")
        type("priya")
        appears("Priya Nair")
        assertFalse(has(says("Tom Okafor")))
        type("p")
        appears("Suggested")
    }

    @Test fun `nobody by that name can be sent your link`() {
        show()
        appears("Suggested")
        type("nobody at all")
        appears("Nobody by that name yet")
        page.onNodeWithText("Send them your link. Once they join, they can add you in one tap.").assertIsDisplayed()
        button("Invite a friend").performClick()
        val sent = shadowOf(page.activity).nextStartedActivity.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)!!
        assertEquals("Add me on Book Worms\nhttps://bookworms.live/people/sam", sent.getStringExtra(Intent.EXTRA_TEXT))
    }

    @Test fun `the link is at the end of the list too, once your name is known`() {
        me = null
        show()
        appears("Suggested")
        assertFalse(has(says("Invite a friend")))
        assertNull(shadowOf(page.activity).nextStartedActivity)
    }

    @Test fun `a search that didn't work doesn't say there's nobody`() {
        show()
        appears("Suggested")
        service.before = { if (it.startsWith("findPeople")) throw lost }
        type("priya")
        appears("Couldn't search for people")
        assertFalse(has(says("Nobody by that name yet")))
        service.before = {}
        button("Try again").performClick()
        page.mainClock.advanceTimeBy(350)
        appears("Priya Nair")
    }

    @Test fun `a request can be taken back, and somebody blocked let in again`() {
        show()
        appears("Suggested")
        reach("Cancel")
        button("Cancel").performClick()
        goes("Tom Okafor")
        reach("Unblock")
        button("Unblock").performClick()
        goes("Zed Moss")
        until { service.youAsked.isEmpty() && service.blockedIds.isEmpty() }
    }

    @Test fun `without friends it says how to find them`() {
        service.friendIds = emptyList()
        show()
        appears("No friends yet. Search for someone by name or @username, or add people from your clubs.")
    }

    @Test fun `a name of one letter less finds friends only by what's in it`() {
        service.people += reader("leona", "Leona Hart")
        show()
        appears("Suggested")
        type("leo")
        appears("Leona Hart")
        assertTrue(has(isHeading() and hasText("Your friends")))
        assertEquals(1, page.onAllNodes(hasText("Leo Park")).fetchSemanticsNodes().size)
    }

    @Test fun `what you typed is still there when the phone was turned`() {
        show()
        appears("Suggested")
        type("priya")
        appears("Priya Nair")
        turn.emulateSavedInstanceStateRestore()
        appears("Priya Nair")
        assertFalse(has(says("Suggested")))
        assertTrue(has(hasSetTextAction() and hasText("priya")))
    }
}
