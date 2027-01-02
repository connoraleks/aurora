package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.social.SocialPage
import live.bookworms.app.social.SocialPart
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** The books you read together and are asked to, among what waits for you on Social. */
class BuddyRowTest : OnPeople() {
    @Before fun reads() {
        service.withNotes().withBuddies()
    }

    private fun show() = shows { SocialPage(SocialPart.Friends, {}, activity, store, doors, true, clubs, league, {}, between, buddies, loans, adding, messages, now = { time }) }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun refuses(vararg parts: String) { service.before = { asked -> if (parts.any(asked::startsWith)) throw BackendError(500, "XX000", "no") } }

    @Test fun `after the requests, those you're asked into first, and each says how it stands`() {
        show()
        val words = listOf("Friend request", "Buddy read · Ana Reyes invited you", "Buddy read · With Ana and Leo · you're at 41% · This week: Chapters 6–10", "Ana Reyes thinks you'd like it")
        words.forEach(::appears)
        val places = words.map { page.onAllNodes(hasText(it), useUnmergedTree = true)[0].getUnclippedBoundsInRoot().top }
        assertEquals(places.sorted(), places)
        assertTrue(has(says("${3 + service.askedYou.size + 2} waiting")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `without days and a place it says less`() {
        service.buddyReads = listOf(buddyRead("b", ROADS, service.buddy(ME, null), service.buddy("ana")))
        show()
        appears("Buddy read · With Ana")
        assertFalse(has(says("you're at")) || has(says("This week")))
    }

    @Test fun `it leads to its page, also before you answer`() {
        show()
        appears("With Ana and Leo")
        page.onNode(hasClickAction() and hasText("With Ana and Leo", substring = true)).press()
        page.onNode(hasClickAction() and hasText("Ana Reyes invited you", substring = true)).press()
        assertEquals(listOf("buddy read b-salt", "buddy read b-emma"), opened)
    }

    @Test fun `joined, it stays and says who with`() {
        show()
        appears("Ana Reyes invited you")
        called("Join, Emma").press()
        appears("Buddy read · With Ana and Priya · you're at 0%")
        assertFalse(has(says("invited you")))
        assertEquals(listOf("answerBuddyRead b-emma true"), service.asked.filter { it.startsWith("answer") })
    }

    @Test fun `declined, it's gone`() {
        show()
        appears("Ana Reyes invited you")
        called("Decline, Emma").press()
        goes("Ana Reyes invited you")
        assertEquals(listOf("answerBuddyRead b-emma false"), service.asked.filter { it.startsWith("answer") })
        appears("With Ana and Leo")
    }

    @Test fun `two taps answer once, and what didn't go says so`() {
        show()
        appears("Ana Reyes invited you")
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answer")) { gate.await(); throw BackendError(500, "XX000", "no") } }
        repeat(2) { called("Join, Emma").press() }
        page.waitForIdle()
        gate.complete(Unit)
        appears("That didn't go through.")
        assertEquals(1, service.asked.count { it.startsWith("answer") })
        dialog("OK").press()
        appears("Ana Reyes invited you")
    }

    @Test fun `it says which of them couldn't be asked`() {
        refuses("buddyReads")
        show()
        appears("Couldn't load your buddy reads.")
        appears("Trust me")
        refuses("buddyReads", "notesForYou")
        later { between.load(force = true); buddies.load(force = true) }
        appears("Couldn't load your friends' notes and buddy reads.")
        refuses("notesForYou")
        later { buddies.load(force = true) }
        appears("Couldn't load your friends' notes.")
        appears("With Ana and Leo")
        service.before = {}
        button("Try again").press()
        goes("Couldn't load")
    }

    @Test fun `who invited you and is blocked takes it along`() {
        service.buddyReads = service.buddyReads.map { read -> if (read.id == "b-emma") read.copy(members = read.members.filter { it.person.id != "priya" }) else read }
        show()
        appears("Ana Reyes invited you")
        later { store.block(service.somebody("ana")) }
        goes("invited you")
        appears("Buddy read · With Leo")
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `everything is big enough with large words`() {
        show()
        appears("waiting")
        page.everyTargetIsBigEnough()
    }
}
