package live.bookworms.app.friends

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.row
import live.bookworms.app.social.SocialPage
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.NoteKind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.robolectric.annotation.Config

/** What waits for you on Social: requests, what friends recommend, and their notes. */
class ForYouTest : OnPeople() {
    @Before fun notes() {
        service.withNotes()
    }

    private val emma get() = service.noteOf("n-rec", "ana", words = "This is so you. Trust me.", book = EMMAS)
    private fun show(covers: Boolean = true) = shows { SocialPage(SocialPart.Friends, {}, activity, store, doors, covers, clubs, league, {}, between, buddies, loans, adding, messages, now = { time }) }
    private fun SemanticsNodeInteraction.press() = performSemanticsAction(SemanticsActions.OnClick)
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun only(vararg ids: String) {
        service.askedYou = emptyList()
        service.notesToYou = service.notesToYou.filter { it.id in ids }
        service.notesAhead = service.notesAhead.filter { it.id in ids }
    }
    private fun mine(title: String, bookId: String, status: String = "finished") {
        service.books += row(title, status, id = "c-$bookId").let { it.copy(book = it.book.copy(id = bookId)) }
        later { yourBooks.load() }
        page.waitForIdle()
    }

    @Test fun `requests first, then books, then notes you got to, then those that wait, all counted`() {
        show()
        val words = listOf("Friend request", "Ana Reyes thinks you'd like it", "Leo Park left you a note at 20% in The Salt Road", "Ana Reyes left you a note in The Salt Road")
        words.forEach(::appears)
        val places = words.map { page.onAllNodes(hasText(it), useUnmergedTree = true)[0].getUnclippedBoundsInRoot().top }
        assertEquals(places.sorted(), places)
        assertTrue(has(hasContentDescription("${3 + service.askedYou.size} waiting")))
        assertTrue(has(hasText("“This is so you. Trust me.”")) && has(hasText("That storm!", substring = true)))
        assertTrue(has(hasText("Opens when you reach 63%.", substring = true)))
        page.everyTargetIsBigEnough()
    }

    @Test fun `any one of them is enough`() {
        only("n-wait")
        show()
        appears("1 waiting")
        assertTrue(has(isHeading() and hasText("For you")))
    }

    @Test fun `with nothing it isn't there`() {
        only()
        show()
        appears("Activity")
        until { "notesForYou" in service.asked }
        page.waitForIdle()
        assertFalse(has(hasText("For you")))
    }

    @Test fun `wanted, it's in your library and the row is gone`() {
        only("n-rec")
        show()
        appears("Emma")
        called("Want to read, Emma").press()
        goes("thinks you'd like it")
        assertEquals("want_to_read", service.books.single { it.bookId == "emma" }.status)
        assertEquals("Added to Want to read", notes.now.value?.text)
        assertFalse("the friend hears that you have it", service.asked.any { it.startsWith("dismiss") })
    }

    @Test fun `one that's yours already stays as it is`() {
        only("n-rec")
        show()
        appears("Emma")
        mine("Emma", "emma")
        called("Want to read, Emma").press()
        goes("thinks you'd like it")
        assertEquals("finished", service.books.single { it.bookId == "emma" }.status)
        assertFalse(service.asked.any { it.startsWith("shelve") || it.startsWith("setStatus") })
        assertEquals("Already in Read.", notes.now.value?.text)
        assertTrue("dismissRecommendation n-rec" in service.asked)
    }

    @Test fun `what can't be added stays and says why`() {
        only("n-rec")
        show()
        appears("Emma")
        service.before = { if (it.startsWith("shelve")) throw BackendError(500, "XX000", "no") }
        called("Want to read, Emma").press()
        appears("Couldn't add Emma.")
        dialog("OK").press()
        goes("Couldn't add Emma.")
        appears("Ana Reyes thinks you'd like it")
    }

    @Test fun `not for you, it goes without a word`() {
        only("n-rec")
        show()
        appears("Emma")
        called("Not for me, Emma").press()
        goes("thinks you'd like it")
        assertTrue("dismissRecommendation n-rec" in service.asked)
        assertEquals(null, notes.now.value)
    }

    @Test fun `only words can be reported`() {
        only("n-rec")
        show()
        appears("Emma")
        called("Report, Emma").press()
        appears("Report note")
        called("Cancel").press()
        service.notesToYou = listOf(emma.copy(id = "n-bare", body = null))
        later { between.load(force = true) }
        goes("Trust me")
        appears("Ana Reyes thinks you'd like it")
        assertFalse(has(hasContentDescription("Report, Emma")))
    }

    @Test fun `words are covered when you asked for that`() {
        only("n-rec")
        service.notesToYou = listOf(emma.copy(body = "Holy shit, read it."))
        show()
        appears("read it.")
        assertFalse(has(says("shit")))
    }

    @Test fun `each leads to its book`() {
        show()
        appears("Trust me")
        called("Emma").press()
        button("See the book").press()
        page.onNode(hasClickAction() and hasText("Ana Reyes left you a note in The Salt Road")).press()
        assertEquals(listOf("book emma", "book salt", "book salt"), opened)
    }

    @Test fun `held, the cover offers what any book of somebody else's does`() {
        only("n-rec")
        show()
        appears("Emma")
        called("Emma").performSemanticsAction(SemanticsActions.OnLongClick)
        appears("See the book")
        assertFalse("nobody here to do it", has(hasText("Recommend to a friend")))
        pick("See the book")
        assertEquals(listOf("book emma"), opened)
    }

    @Test fun `notes that can't be asked don't hide the requests`() {
        service.before = { if (it == "notesForYou") throw BackendError(500, "XX000", "no") }
        show()
        appears("Friend request")
        appears("Couldn't load your friends' notes.")
        service.before = {}
        button("Try again").press()
        appears("Trust me")
        goes("Couldn't load your friends' notes.")
    }

    @Test fun `also with no request it says so`() {
        service.askedYou = emptyList()
        service.before = { if (it == "notesForYou") throw BackendError(500, "XX000", "no") }
        show()
        appears("Couldn't load your friends' notes.")
        assertFalse(has(says("waiting")))
    }

    @Test fun `one you got to can be removed`() {
        only("n-read")
        show()
        appears("That storm!")
        called("More for Leo Park's note").press()
        pick("Remove")
        dialog("Remove").press()
        goes("That storm!")
        assertTrue("deleteFriendNote n-read" in service.asked)
    }

    @Test fun `who you block takes theirs along`() {
        only("n-rec", "n-read", "n-wait")
        show()
        appears("3 waiting")
        later { store.block(service.somebody("ana")) }
        appears("1 waiting")
        assertFalse(has(says("Ana Reyes thinks")))
    }

    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `everything is big enough with large words`() {
        only("n-rec", "n-read", "n-wait")
        service.notesToYou += service.noteOf("n-long", "leo", NoteKind.Spot, "a".repeat(280), 10.0, reached = true)
        show()
        appears("waiting")
        page.everyTargetIsBigEnough()
    }
}
