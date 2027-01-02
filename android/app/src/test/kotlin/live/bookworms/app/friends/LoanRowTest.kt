package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.social.SocialPage
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.Borrowing
import live.bookworms.rules.Lending
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** What waits for you on Social about the paper books that go around: who would like one of yours, and what goes back. */
class LoanRowTest : OnPeople() {
    private val broken = BackendError(500, "XX000", "no")
    private val asks = "Ana would like to borrow it"
    private val goesBack = "Goes back to Leo by Jan 2"

    @Before fun lending() {
        service.withLending().askedYou = emptyList()
    }

    private fun show() = shows { SocialPage(SocialPart.Friends, {}, activity, store, doors, true, clubs, league, {}, between, buddies, loans, adding, messages, now = { time }) }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun returns(becomes: (Borrowing) -> Borrowing) { service.borrowing = service.borrowing.map { if (it.lent) becomes(it) else it } }

    @Test fun `after the requests and before the buddy reads, all counted`() {
        service.withBuddies().withLending()
        show()
        val words = listOf("Friend request", asks, goesBack, "Buddy read")
        words.forEach(::appears)
        val places = words.map { page.onAllNodes(hasText(it, substring = true), useUnmergedTree = true)[0].getUnclippedBoundsInRoot().top }
        assertEquals(places.sorted(), places)
        assertTrue(has(says("“No rush, any time after the holidays”")))
        assertTrue(has(hasContentDescription("${service.askedYou.size + 2 + service.buddyReads.size} waiting")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `lent, its row is gone`() {
        show()
        appears(asks)
        called("Lend it: The Paper Comet").press()
        goes(asks)
        assertEquals(1, service.asked.count { it == "answerLoan r-ana true" })
        assertEquals("leo and ana have one each", setOf("leo", "ana"), service.lending.mapNotNullTo(HashSet()) { it.loan?.person?.id })
        appears(goesBack)
    }

    @Test fun `not now, and that can be taken back`() {
        show()
        appears(asks)
        called("Not now: The Paper Comet").press()
        goes(asks)
        assertTrue("answerLoan r-ana false" in service.asked)
        until { notes.now.value?.text == Lending.SAID_NOT_NOW }
        page.runOnIdle { notes.undo() }
        appears(asks)
    }

    @Test fun `what can't be answered stays and says why`() {
        show()
        appears(asks)
        service.before = { if (it.startsWith("answerLoan")) throw broken }
        called("Lend it: The Paper Comet").press()
        appears("That didn't go through.")
        dialog("OK").press()
        goes("That didn't go through.")
        appears(asks)
    }

    @Test fun `a book that goes back soon can be given back, or kept two more weeks`() {
        show()
        appears(goesBack)
        called("Two more weeks: The Clockwork Pear").press()
        goes(goesBack)
        assertEquals("2027-01-16", service.borrowing.single { it.lent }.dueOn)
        returns { it.copy(askedBack = true) }
        later { loans.load(force = true) }
        appears("Leo asked for it back")
        assertFalse("its owner needs it", has(hasContentDescription("Two more weeks: The Clockwork Pear")))
        called("I gave it back: The Clockwork Pear").press()
        goes("Leo asked for it back")
        assertTrue("returnLoan l-pear" in service.asked)
    }

    @Test fun `one that goes back later doesn't wait for you`() {
        returns { it.copy(dueOn = "2027-01-04") }
        show()
        appears(asks)
        assertFalse(has(says("Goes back to Leo")))
        assertTrue(has(hasContentDescription("1 waiting")))
    }

    @Test fun `each leads to your copy of it, and holding one offers what any book of yours does`() {
        later { yourBooks.load() }
        show()
        appears(goesBack)
        called("The Clockwork Pear").press()
        called("The Paper Comet").press()
        assertEquals(listOf("book book-pear", "book book-comet"), opened)
        returns { it.copy(book = it.book.copy(id = "other-edition")) }
        later { loans.load(force = true) }
        until { loans.mine.value.borrowing?.any { it.book.id == "other-edition" } == true }
        called("The Clockwork Pear").press()
        assertEquals("yours, not the edition your friend has", "book book-pear", opened.last())
    }

    @Test fun `loans that can't be asked are said, and asked again`() {
        service.before = { if (it == "myLending" || it == "notesForYou") throw broken }
        show()
        appears("Couldn't load your friends' notes and loans.")
        service.before = { if (it == "myBorrowing" || it == "buddyReads" || it == "notesForYou") throw broken }
        button("Try again").press()
        appears("Couldn't load your friends' notes, buddy reads and loans.")
        service.before = {}
        button("Try again").press()
        goes("Couldn't load")
        appears(asks)
        appears(goesBack)
    }

    @Test fun `who you block is gone from it`() {
        show()
        appears(asks)
        later {
            store.block(service.somebody("ana"))
            store.block(service.somebody("leo"))
        }
        goes(asks)
        goes(goesBack)
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    fun `with the largest words on a small phone everything can be tapped`() {
        show()
        to(asks)
        page.everyTargetIsBigEnough()
        to(goesBack)
        page.everyTargetIsBigEnough()
    }
}
