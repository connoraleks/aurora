package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.CopyState
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Lending
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** What your friends would lend you, and free books to send them. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class LendingPageTest : OnPeople() {
    private val shared = mutableListOf<SharedBook>()
    private val broken = BackendError(500, "XX000", "no")

    @Before fun lends() { service.withLending() }

    private fun show() = shows { LendingPage(loans, yourBooks, doors, { "2026-12-31" }, { shared += it }) { opened += "back" } }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) { page.runOnIdle { page.activity.lifecycleScope.launch { work() } } }
    private fun friend(says: String) = hasContentDescription("Friend") and hasStateDescription(says)
    private fun refuses(part: String, error: BackendError = broken) { service.before = { if (it.startsWith(part)) throw error } }

    @Test fun `what you can ask for stands first, then what's out, each said whole`() {
        show()
        appears("Ask to borrow")
        assertTrue(has(isHeading() and hasText("Ask to borrow") and hasText("1 book")))
        to("The Glass Orchard, Ana's copy, Ana").press()
        to("Lent out")
        assertTrue(has(isHeading() and hasText("Lent out") and hasText("2 books")))
        to("The Salt Road, Ana's copy, You're 2nd").press()
        to("The Clockwork Pear, Leo's copy, With you").press()
        assertEquals("the one with you is your own book", listOf("borrow ana-orchard", "borrow ana-salt", "book book-pear"), opened)
    }

    @Test fun `one friend's only, once more than one lends`() {
        show()
        until { has(friend("All friends, 3 books")) }
        page.onNode(friend("All friends, 3 books")).press()
        pick("Leo Park (1)")
        until { has(friend("Leo Park, 1 book")) }
        assertFalse(has(says("The Glass Orchard")))
        later { store.block(service.somebody("leo")) }
        appears("The Glass Orchard")
        assertFalse("only Ana is left, and hers all show", has(hasContentDescription("Friend")))
        assertFalse(has(says("Leo")))
    }

    @Test fun `two friends' copies of one book are two`() {
        service.friendsLend += FriendCopy("leo-orchard", service.somebody("leo"), ORCHARD, CopyState.Home, null)
        show()
        to("The Glass Orchard, Leo's copy, Leo").press()
        to("The Glass Orchard, Ana's copy, Ana").press()
        assertEquals(listOf("borrow leo-orchard", "borrow ana-orchard"), opened)
    }

    @Test fun `the way to your own lending shelf, when there is one`() {
        show()
        to("2 books of yours on your own lending shelf").press()
        assertEquals(listOf("your lending"), opened)
        service.lending = emptyList()
        later { loans.load(force = true) }
        goes("your own lending shelf")
    }

    @Test fun `a free book goes to a friend, or opens`() {
        show()
        to("Free to share")
        to(Lending.FREE)
        to("Send Emma to a friend").press()
        assertEquals(listOf(SharedBook("emma", "Emma")), shared)
        to("Ebook and audiobook").press()
        assertEquals(listOf("book emma"), opened)
        to("Send The Time Machine to a friend")
    }

    @Test fun `nobody lends anything yet`() {
        service.friendsLend = emptyList()
        show()
        appears(Lending.EMPTY_TITLE)
        button("Open your Library").press()
        assertEquals(listOf("library"), opened)
        to("Free to share")
    }

    @Test fun `what couldn't be asked isn't nothing`() {
        refuses("friendsLending")
        show()
        appears("Couldn't load what friends lend.")
        assertFalse(has(says(Lending.EMPTY_TITLE)))
        to("Free to share")
        service.before = {}
        to("Try again").press()
        appears("The Glass Orchard")
    }

    @Test fun `free books that couldn't be asked say so, and yours aren't counted`() {
        service.before = { if (it == "freeToShare" || it == "myLending") throw BackendError(null, "offline", "") }
        show()
        to("You're not connected. Connect to see the free books.")
        nowhere(says("your own lending shelf"))
        service.before = {}
        to("Try again").press()
        appears("Ebook and audiobook")
    }

    @Test fun `old ones say they may be out of date`() {
        show()
        appears("The Glass Orchard")
        refuses("friendsLending")
        later { loans.loadShelf(force = true) }
        appears("These may be out of date.")
        assertTrue(has(says("The Glass Orchard")))
    }

    @Test fun `whoever you block is gone at once, also as who has one`() {
        show()
        to("The Salt Road, Ana's copy, You're 2nd")
        later { store.block(service.somebody("ana")) }
        goes("The Salt Road")
        assertFalse(has(says("Ana")))
    }

    @Test @Config(qualifiers = "w320dp-h891dp-xhdpi", fontScale = 2f)
    fun `everything can be tapped on a small phone with large words`() {
        show()
        appears("Ask to borrow")
        page.everyTargetIsBigEnough()
        to("Send Emma to a friend")
        page.everyTargetIsBigEnough()
    }
}
