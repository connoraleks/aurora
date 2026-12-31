package live.bookworms.app.social

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToNodeAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.library.BookActions
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SocialPageTest : OnPeople() {
    private var part by mutableStateOf(SocialPart.Friends)

    private fun show() = shows { SocialPage(part, { part = it }, activity, store, doors, covers = true, now = { time }) }
    private fun faces() = page.onNode(hasScrollToNodeAction() and hasContentDescription("Your friends"))

    @Test fun `it opens on Friends, and the switch leads to clubs and messages`() {
        show()
        page.onNode(isHeading() and hasText("Social")).assertIsDisplayed()
        page.onNode(isSelectable() and hasText("Friends")).assertIsSelected()
        page.onNode(isSelectable() and hasText("Clubs")).performClick()
        page.onNodeWithText("Your clubs will be here.").assertIsDisplayed()
        page.onNode(isSelectable() and hasText("Messages")).performClick()
        page.onNodeWithText("Your messages will be here.").assertIsDisplayed()
        page.onNode(isSelectable() and hasText("Friends")).performClick()
        appears("See all 2")
    }

    @Test fun `whoever reads now stands first, with the book and how long, and then who was around last`() {
        show()
        appears("See all 2")
        appears("18 min")
        val leo = called("Leo Park, reading Emma for 18 min").fetchSemanticsNode().boundsInRoot
        val ana = called("Ana Reyes, 62% through The Salt Road · 2h").fetchSemanticsNode().boundsInRoot
        assertTrue(leo.left < ana.left)
        page.everyTargetIsBigEnough()
        called("Ana Reyes, 62% through The Salt Road · 2h").performClick()
        button("See all 2").performClick()
        called("Add a friend").performClick()
        assertEquals(listOf("person ana_reads", "people", "find people"), opened)
    }

    @Test fun `holding a friend offers their page and the book they're in`() {
        show()
        appears("18 min")
        for (choice in listOf("View profile", "View book")) {
            called("Leo Park, reading Emma for 18 min").performSemanticsAction(SemanticsActions.OnLongClick)
            pick(choice)
        }
        assertEquals(listOf("person leo_reads", "book emma"), opened)
    }

    @Test fun `a friend nothing is known of has only a page`() {
        service.readers = emptyList()
        service.friendsLogs = emptyList()
        service.around = emptyMap()
        show()
        appears("See all 2")
        called("Ana Reyes").performSemanticsAction(SemanticsActions.OnLongClick)
        appears("View profile")
        assertFalse(has(hasText("View book")))
    }

    @Test fun `how long goes on while you look, and a book nobody turned a page of isn't being read`() {
        show()
        appears("18 min")
        time = NOON.plusSeconds(120)
        page.mainClock.advanceTimeBy(60_000)
        appears("20 min")
        time = NOON.plusSeconds(600)
        page.mainClock.advanceTimeBy(60_000)
        goes("20 min")
    }

    @Test fun `without friends it says what they're for`() {
        service.friendIds = emptyList()
        show()
        appears("Friends see your library and progress, even outside a club.")
        assertFalse(has(says("See all")))
        called("Add a friend").performClick()
        assertEquals(listOf("find people"), opened)
    }

    @Test fun `a request waits for you with who it's from, and accepting makes you friends`() {
        show()
        appears("For you")
        page.onNodeWithContentDescription("1 waiting").assertIsDisplayed()
        page.onNodeWithText("Friend request").assertIsDisplayed()
        page.onNode(hasClickAction() and hasText("Ines Duarte")).performClick()
        assertEquals(listOf("person ines_reads"), opened)
        button("Accept").performClick()
        goes("For you")
        appears("See all 3")
        faces().performScrollToNode(hasContentDescription("Ines Duarte"))
        assertTrue("ines" in service.friendIds)
    }

    @Test fun `declining only takes it away`() {
        show()
        appears("For you")
        button("Decline").performClick()
        goes("For you")
        appears("See all 2")
        until { service.askedYou.isEmpty() }
    }

    @Test fun `what fails comes back and says why`() {
        show()
        appears("For you")
        service.before = { throw lost }
        button("Accept").performClick()
        appears("OK")
        page.onNode(isDialog()).assertIsDisplayed()
        page.onNode(hasText(BookActions.OFFLINE.substringBefore(". "), substring = true) and hasAnyAncestor(isDialog())).assertIsDisplayed()
        button("OK").performClick()
        page.onNodeWithText("Friend request").assertIsDisplayed()
    }

    @Test fun `when nobody can say who your friends are it can be asked again`() {
        service.before = { throw lost }
        show()
        appears("You're not connected. Connect to see your friends.")
        service.before = {}
        button("Try again").performClick()
        appears("See all 2")
    }

    @Test fun `what's from last time says so, and a pull asks again`() {
        show()
        appears("See all 2")
        service.before = { throw lost }
        fun pull() = page.onNode(hasScrollToNodeAction() and hasAnyAncestor(hasScrollToNodeAction()).not()).performTouchInput { swipeDown() }
        pull()
        appears("These may be out of date. You're not connected.")
        service.before = {}
        pull()
        goes("These may be out of date.")
    }
}
