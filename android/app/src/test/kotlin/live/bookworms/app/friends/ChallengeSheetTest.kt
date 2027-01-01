package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** Asking a friend to read against you. */
class ChallengeSheetTest : OnPeople() {

    @Before fun books() {
        service.withLeague().duels = emptyList()
        service.books = listOf(row("Persuasion", "finished"), row("Emma"), row("Ulysses", "want_to_read"), row("Dune", "paused"))
    }

    private fun open(first: String? = null) {
        runBlocking { store.load() }
        shows { ChallengeSheet(league, store, yourBooks, first) { opened += "closed" } }
        appears("Challenge a friend")
    }

    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun way(label: String) = page.onNode(isSelectable() and hasText(label, substring = true))
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun sent() = service.asked.filter { it.startsWith("createDuel") }
    private fun list(name: String) = page.onNode(isSelectable() and hasText(name))

    @Test fun `it starts with a week of pages against the first of them`() {
        open()
        for (words in listOf("Whoever reads the most pages, in any format.", "Whoever reads on the most days. Good for steady readers.", "Pick a book you both want to read. First to finish it wins.")) assertTrue(words, has(says(words)))
        way("Most pages").assertIsSelected()
        way("One week").assertIsSelected()
        val first = service.friendIds.first()
        button("Send challenge").press()
        appears("Challenge sent")
        appears("The clock starts when they accept.")
        assertEquals(listOf("createDuel $first Pages 7 null"), sent())
        assertFalse(has(hasText("Send challenge")))
        called("Close").press()
        until { opened == listOf("closed") }
        page.everyTargetIsBigEnough()
    }

    @Test fun `who you came for, two weeks of days`() {
        open("leo")
        called("Friend: Leo Park").assertExists()
        way("Most days read").press()
        way("Two weeks").press()
        button("Send challenge").press()
        appears("Challenge sent")
        assertEquals(listOf("createDuel leo Days 14 null"), sent())
    }

    @Test fun `a race through a book you read or want to read`() {
        open("leo")
        way("First to finish a book").press()
        appears("Book: Emma")
        assertFalse("it takes as long as it takes", has(hasText("One week")))
        called("Book: Emma").press()
        appears("Ulysses")
        assertFalse("those you've read or put aside", has(hasText("Persuasion")) || has(hasText("Dune")))
        list("Ulysses").press()
        appears("Book: Ulysses")
        button("Send challenge").press()
        appears("Challenge sent")
        assertEquals(listOf("createDuel leo Finish null book-Ulysses"), sent())
    }

    @Test fun `without a book to race through it says what to do`() {
        service.books = listOf(row("Persuasion", "finished"))
        open()
        way("First to finish a book").press()
        appears("Add the book to your library first, then pick it here.")
        button("Send challenge").assertIsNotEnabled()
        way("Most pages").press()
        button("Send challenge").assertIsEnabled()
    }

    @Test fun `books that couldn't be asked aren't none`() {
        service.before = { if (it == "library") throw lost }
        open()
        way("First to finish a book").press()
        appears("You're not connected. Connect to see your library.")
        assertFalse(has(says("Add the book")))
    }

    @Test fun `a no is said in the sheet, which stays as it is`() {
        open("leo")
        service.before = { if (it.startsWith("createDuel")) throw BackendError(400, "22023", "finish one of your duels first (five at a time)") }
        way("Most days read").press()
        button("Send challenge").press()
        appears("Finish one of your duels first (five at a time).")
        way("Most days read").assertIsSelected()
        service.before = {}
        button("Send challenge").press()
        appears("Challenge sent")
    }

    @Test fun `it's sent once, and turning keeps what you picked and what came of it`() {
        open()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("createDuel")) answer.await() }
        called("Friend: ${service.somebody(service.friendIds.first()).displayName}").press()
        list("Leo Park").press()
        way("Most days read").press()
        way("Two weeks").press()
        turn.emulateSavedInstanceStateRestore()
        called("Friend: Leo Park").assertExists()
        way("Two weeks").assertIsSelected()
        button("Send challenge").press()
        page.waitForIdle()
        called("Send challenge").assertIsNotEnabled()
        answer.complete(Unit)
        appears("Challenge sent")
        turn.emulateSavedInstanceStateRestore()
        appears("Challenge sent")
        assertEquals(1, sent().size)
    }

    @Test fun `one that fails after you closed it is told`() {
        open()
        val answer = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("createDuel")) { answer.await(); throw BackendError(500, "XX000", "no") } }
        button("Send challenge").press()
        called("Cancel").press()
        until { opened == listOf("closed") }
        answer.complete(Unit)
        until { notes.now.value?.text == "Couldn't send the challenge. Try again." }
    }

    @Test fun `who stops being your friend meanwhile can't be picked, and nobody takes their place by itself`() {
        open("leo")
        service.friendIds = listOf("ana")
        later { store.load(force = true) }
        appears("Friend: Pick one")
        button("Send challenge").assertIsNotEnabled()
        called("Friend: Pick one").press()
        appears("Ana Reyes")
        assertFalse(has(hasText("Leo Park")))
        list("Ana Reyes").press()
        button("Send challenge").assertIsEnabled()
    }

    @Test fun `friends that couldn't be asked aren't waited for forever`() {
        service.before = { if (it == "friendships") throw lost }
        open()
        appears("You're not connected. Connect to see your friends.")
        assertFalse(has(hasText("Send challenge")))
        service.before = {}
        button("Try again").press()
        appears("Send challenge")
    }

    @Test fun `without a friend it says so`() {
        service.friendIds = emptyList()
        open()
        appears("Add a friend first, then you can challenge them here.")
        assertFalse(has(hasText("Send challenge")))
    }

    @Test fun `two friends by one name are told apart`() {
        service.people = service.people.map { if (it.person.id == "ana" || it.person.id == "leo") it.copy(person = it.person.copy(displayName = "Sam")) else it }
        open("leo")
        called("Friend: Sam (@leo_reads)").assertExists()
    }

    @Config(qualifiers = "w320dp-h1600dp-xhdpi", fontScale = 2f)
    @Test fun `the largest text on the smallest phone`() {
        open()
        page.everyTargetIsBigEnough()
    }
}
