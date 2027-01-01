package live.bookworms.app.friends

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.CopyState
import live.bookworms.rules.FriendCopy
import live.bookworms.rules.Person
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** One friend's copy: who has it, who waits, and asking for it. */
@RunWith(RobolectricTestRunner::class)
@Config(qualifiers = "w411dp-h891dp-xhdpi")
class BorrowPageTest : OnPeople() {
    private var me: Person? by mutableStateOf(service.you)
    private val broken = BackendError(500, "XX000", "no")

    @Before fun lends() { service.withLending() }

    private fun show(copy: String) = shows { BorrowPage(copy, loans, yourBooks, me, doors, { "2026-12-31" }) { opened += "back" } }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) { page.runOnIdle { page.activity.lifecycleScope.launch { work() } } }
    private fun field() = page.onNode(hasSetTextAction() and hasText("Add a message"))
    private fun refuses(part: String, error: BackendError = broken) { service.before = { if (it.startsWith(part)) throw error } }
    private fun asked(part: String) = service.asked.filter { it.startsWith(part) }

    @Test fun `a copy at home is asked for with a message, and the request can be taken back`() {
        show("ana-orchard")
        appears("Borrow Ana's copy")
        assertTrue(has(says("Ida Renn · 4 weeks each")))
        assertFalse("nobody waits", has(says("Waitlist")))
        assertTrue(has(says("Ana sees this, and says yes when they're ready to hand it over.")))
        field().performTextInput(" Whenever suits you ")
        button("Ask to borrow").press()
        appears("Waiting for Ana to say yes.")
        assertEquals(listOf("askToBorrow ana-orchard 'Whenever suits you'"), asked("askToBorrow"))
        assertTrue(has(says("When Ana says yes, it's in your Library, under Borrowed.")))
        assertTrue("you're in line", has(hasText("You") and hasText("Asked Dec 31")))
        assertFalse(has(hasSetTextAction()))
        button("Take back your request").press()
        until { has(hasSetTextAction()) }
        assertEquals(1, asked("cancelLoan").size)
        assertFalse("what was sent isn't there again", has(says("Whenever")))
    }

    @Test fun `one that's out says who has it and who waits, in order`() {
        show("ana-salt")
        appears("Waitlist")
        assertTrue(has(hasText("Priya has it now") and hasText("62% in, due back Jan 6")))
        assertTrue(has(hasText("1") and hasText("A friend of Ana") and hasText("Asked Dec 27")))
        assertTrue(has(hasText("2") and hasText("You") and hasText("Asked Dec 29")))
        assertTrue(has(says("No return date")))
        assertTrue(has(says("You're 2nd on the waitlist.")))
        button("Leave the waitlist").press()
        until { has(hasText("Join the waitlist")) }
        assertTrue(has(says("Ana sees this. You can leave the waitlist at any time.")))
        button("Join the waitlist").press()
        appears("You're 2nd on the waitlist.")
        assertEquals(listOf("askToBorrow ana-salt ''"), asked("askToBorrow"))
    }

    @Test fun `the one with you opens its book`() {
        show("leo-pear")
        appears("You have Leo's copy")
        assertTrue(has(hasText("You have it now")))
        button("Open the book").press()
        assertEquals(listOf("book book-pear"), opened)
        assertFalse(has(hasSetTextAction()))
    }

    @Test fun `somebody who said not now isn't asked again so soon`() {
        service.friendsLend = listOf(FriendCopy("ana-orchard", service.somebody("ana"), ORCHARD, CopyState.Home, 28, notNow = true))
        show("ana-orchard")
        appears("Ana said not right now. You can ask again in a couple of weeks.")
        assertFalse(has(hasSetTextAction()) || has(hasText("Ask to borrow")))
    }

    @Test fun `too long a message is pointed out and kept`() {
        show("ana-orchard")
        until { has(hasSetTextAction()) }
        field().performTextInput("a".repeat(201))
        appears("That's 201 characters. This can have 200.")
        assertTrue("it can't be sent", page.onNode(hasText("Ask to borrow")).fetchSemanticsNode().config.contains(androidx.compose.ui.semantics.SemanticsProperties.Disabled))
    }

    @Test fun `typed words aren't lost without asking`() {
        show("ana-orchard")
        until { has(hasSetTextAction()) }
        called("Back").press()
        assertEquals(listOf("back"), opened)
        field().performTextInput("Whenever")
        called("Back").press()
        appears("Discard what you wrote?")
        dialog("Keep writing").press()
        goes("Discard what you wrote?")
        assertEquals(1, opened.size)
        button("Ask to borrow").press()
        appears("Waiting for Ana to say yes.")
        called("Back").press()
        assertEquals("what was sent isn't lost", listOf("back", "back"), opened)
    }

    @Test fun `nothing looks asked before it is, and two taps ask once`() {
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("askToBorrow")) gate.await() }
        show("ana-orchard")
        until { has(hasText("Ask to borrow")) }
        val tap = button("Ask to borrow").fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { tap(); tap() }
        until { asked("askToBorrow").isNotEmpty() }
        assertFalse(has(says("Waiting for Ana to say yes.")))
        gate.complete(Unit)
        appears("Waiting for Ana to say yes.")
        assertEquals(1, asked("askToBorrow").size)
    }

    @Test fun `a no says why, and what you wrote stays`() {
        show("ana-orchard")
        until { has(hasSetTextAction()) }
        field().performTextInput("Whenever")
        refuses("askToBorrow", BackendError(400, "P0001", "loan_limit", forReader = "You can wait for 20 books at once."))
        button("Ask to borrow").press()
        appears("You can wait for 20 books at once")
        dialog("OK").press()
        goes("You can wait for 20 books at once")
        assertTrue(has(hasText("Whenever")))
    }

    @Test fun `one that isn't lent anymore says so, and failing to ask doesn't`() {
        refuses("friendsLending")
        show("gone")
        appears("Couldn't load this copy.")
        assertFalse(has(says("isn't on the lending shelf")))
        service.before = {}
        button("Try again").press()
        appears("This copy isn't on the lending shelf now")
    }

    @Test fun `it goes when it leaves the shelf, or its owner is blocked`() {
        show("ana-salt")
        appears("Priya has it now")
        later { store.block(service.somebody("priya")) }
        appears("A friend has it now")
        assertFalse(has(says("Priya")) || has(says("62%")))
        later { store.block(service.somebody("ana")) }
        appears("This copy isn't on the lending shelf now")
        assertFalse(has(says("Ana")))
    }

    @Test fun `one found on a book's page shows before the whole shelf is known`() {
        later { loans.loadOffers("book-orchard") }
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it == "friendsLending null") gate.await() }
        show("ana-orchard")
        appears("Borrow Ana's copy")
        service.friendsLend = emptyList()
        gate.complete(Unit)
        appears("This copy isn't on the lending shelf now")
    }

    @Test @Config(qualifiers = "w320dp-h891dp-xhdpi", fontScale = 2f)
    fun `everything can be tapped on a small phone with large words`() {
        me = null
        show("ana-salt")
        appears("A friend of Ana")
        assertTrue("you're in line also while your own name isn't known", has(hasText("2") and hasText("You")))
        page.everyTargetIsBigEnough()
    }
}
