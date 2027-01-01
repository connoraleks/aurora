package live.bookworms.app.clubs

import android.content.Intent
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.longClick
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.LibraryBook
import live.bookworms.app.data.ME
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Outcome
import live.bookworms.rules.ClubLibrary
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ShelfEdge
import live.bookworms.rules.ShelfLook
import live.bookworms.rules.ShelfStyle
import live.bookworms.rules.SpaceBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** A club's library: what stands there, and how you'd read it and who is where. */
class LibraryPageTest : OnLibrary() {
    private val salt = "The Salt Road, Ines Duarte, 41%"
    private val clock = "The Tidal Clock, Ines Duarte, Get a copy"
    private val moby = "Moby-Dick, Herman Melville, 3 reading it"
    private val garden = "The Secret Garden, Frances Hodgson Burnett, Read"
    private val walden = "Walden, Henry David Thoreau, 4.5 stars"

    private fun sheet(tile: String, title: String) {
        to(hasContentDescription(tile))
        called(tile).press()
        appears(title)
    }

    /** In the question, which lies over the sheet's own. */
    private fun sure() = page.onAllNodes(hasText("Remove") and hasClickAction()).onLast().performClick()

    private fun link() = shadowOf(page.activity).nextStartedActivity?.takeIf { it.action == Intent.ACTION_VIEW }?.dataString

    @Test fun `stands on two shelves`() {
        open()
        for (part in listOf("The club is reading", "Free for everyone")) to(says(part))
        for (tile in listOf(salt, clock, garden, moby, walden)) to(hasContentDescription(tile))
        to(says("2 books"))
        to(says("3 books"))
        to(says("The club never sees which books you have."))
        page.everyTargetIsBigEnough()
    }

    @Test fun `an empty one says what goes there`() {
        open {
            service.libraries = emptyMap()
            service.clubPages = service.clubPages.mapValues { (_, it) -> it.copy(books = emptyList()) }
        }
        to(says("No book picked yet"))
        to(says("The club's next read stands here once an admin chooses it."))
        to(says("Nothing here yet"))
        to(says("Classics with a free ebook or audiobook that everyone in the club can open."))
    }

    @Test fun `says when nobody could be asked, and keeps what it had`() {
        open { fails("clubLibrary", lost) }
        appears("You're not connected. Connect to see the club library.")
        service.before = {}
        button("Try again").press()
        to(hasContentDescription(moby))
        fails("clubLibrary", lost)
        later { model.load() }
        to(says("These may be out of date. You're not connected."))
        to(hasContentDescription(moby))
    }

    @Test fun `holding your own copy has its menu`() {
        open()
        to(hasContentDescription(salt))
        called(salt).performTouchInput { longClick() }
        appears("Log progress")
    }

    @Test fun `a shelf without labels says the same under it`() {
        open(ShelfLook(ShelfStyle.Oak, edge = ShelfEdge.Thin))
        to(hasContentDescription(moby))
        to(hasContentDescription(salt))
        page.everyTargetIsBigEnough()
    }

    @Test @Config(fontScale = 2f, qualifiers = "w320dp-h700dp-xhdpi")
    fun `fits the largest text on a narrow phone`() {
        open { service.libraries += "tide" to listOf(LibraryBook(SpaceBook("b-long", "The Personal History, Adventures, Experience and Observation of David Copperfield the Younger of Blunderstone Rookery", listOf("Charles Dickens")), 1850, "a/b", "1", "ana", "2026-12-20T10:00:00+00:00")) }
        to(hasContentDescription("Charles Dickens", substring = true))
        page.everyTargetIsBigEnough()
        called("The Personal History, Adventures, Experience and Observation of David Copperfield the Younger of Blunderstone Rookery, Charles Dickens, Read or listen").press()
        appears("Get it")
        page.everyTargetIsBigEnough()
    }

    @Test fun `a free book's sheet leads to its editions`() {
        open()
        sheet(moby, "Moby-Dick")
        appears("Herman Melville · 1851")
        appears("Standard Ebooks · download it there")
        button("Get it").press()
        assertEquals("https://standardebooks.org/ebooks/herman-melville/moby-dick", link())
        appears("LibriVox · read by volunteers")
        button("Listen").press()
        assertEquals("https://librivox.org/1234", link())
        appears(ClubLibrary.FREE_NOTE)
    }

    @Test fun `one edition is all it shows`() {
        open()
        sheet(garden, "The Secret Garden")
        appears("Get it")
        without("Listen")
        appears("Nobody has started it yet.")
        appears("You added it Dec 22")
    }

    @Test fun `says who is where and who added it`() {
        open()
        sheet(moby, "Moby-Dick")
        for (line in listOf("In the club", "Ana Reyes", "63%", "Leo Park", "12%", "Former member", "30%", "Ana Reyes added it Dec 20")) appears(line)
        without("Nobody has started it yet.")
        button("Ana Reyes").performClick()
        assertEquals(listOf("person ana_reads"), opened)
    }

    @Test fun `who you blocked isn't named in it`() {
        open {
            service.blockedIds += "ana"
            later { store.load() }
        }
        sheet("Moby-Dick, Herman Melville, 2 reading it", "Moby-Dick")
        appears("Added Dec 20")
        without("Ana Reyes")
    }

    @Test fun `says so when nobody could say who is where`() {
        open { fails("libraryCopies", broken) }
        sheet("Moby-Dick, Herman Melville, Read or listen", "Moby-Dick")
        appears("Couldn't load where everyone is.")
        without("Nobody has started it yet.")
    }

    @Test fun `your own place is your library's`() {
        open()
        sheet(walden, "Walden")
        appears("Henry David Thoreau · You finished it")
        appears("You · Finished")
        without("Log progress")
    }

    @Test fun `leads to the book's page`() {
        open()
        sheet(moby, "Moby-Dick")
        button("Moby-Dick").performClick()
        assertEquals(listOf("book b-moby"), opened)
    }

    @Test fun `starts a free book for you`() {
        open()
        sheet(moby, "Moby-Dick")
        button("Start reading").press()
        page.waitForIdle()
        assertEquals(listOf("read b-moby"), opened)
    }

    @Test fun `the club's own book is logged or started, and says how to get it`() {
        open()
        sheet(salt, "The club is reading")
        appears("Ines Duarte · You're at 41%")
        appears("Your copy")
        button("Log progress").assertIsDisplayed()
        without("Get a copy")
        called("Close").press()
        goes("Log progress")
        sheet(clock, "Up next")
        appears("You need a copy")
        without("In the club")
        appears("Everyone reads their own copy. The club only sees your progress.")
        button("Get a copy").press()
        button("Start reading").press()
        page.waitForIdle()
        assertEquals(listOf("book b-clock", "read b-clock"), opened)
    }

    @Test fun `a start that fails says so`() {
        started = Outcome.Failed("Couldn't add that book. Try again.")
        open()
        sheet(clock, "Up next")
        button("Start reading").press()
        appears("Couldn't add that book.")
    }

    @Test fun `one that's both is read by the club and free`() {
        open { service.libraries += "tide" to service.libraries.getValue("tide") + LibraryBook(ROAD, 2011, "x/y", null, ME, "2026-12-10T10:00:00+00:00") }
        page.onAllNodes(hasContentDescription(salt)).onFirst().performSemanticsAction(SemanticsActions.OnClick)
        appears("Ines Duarte · You're at 41%")
        appears("Get it")
        appears("You added it Dec 10")
    }

    @Test fun `takes one off after asking`() {
        open()
        sheet(moby, "Moby-Dick")
        called("Remove Moby-Dick from the club library").press()
        appears("Take Moby-Dick out of the club library?")
        appears("Anyone reading it keeps their copy and their place.")
        val wait = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("remove")) wait.await() }
        sure()
        page.waitForIdle()
        appears("In the club")
        wait.complete(Unit)
        goes("In the club")
        assertEquals(listOf("removeFromLibrary tide b-moby"), asked("remove"))
        nowhere(hasContentDescription(moby))
    }

    @Test fun `says why it stays`() {
        open()
        sheet(moby, "Moby-Dick")
        fails("remove", broken)
        called("Remove Moby-Dick from the club library").press()
        sure()
        appears("Couldn't remove that book.")
        appears("In the club")
    }

    @Test fun `a member takes off only their own`() {
        open { role(ClubRole.Member) }
        sheet(moby, "Moby-Dick")
        assertEquals(0, page.onAllNodes(hasContentDescription("Remove", substring = true)).fetchSemanticsNodes().size)
        called("Close").press()
        goes("In the club")
        sheet(garden, "The Secret Garden")
        called("Remove The Secret Garden from the club library").assertExists()
    }

    @Test fun `goes when somebody else took the book off`() {
        open()
        sheet(moby, "Moby-Dick")
        service.libraries += "tide" to service.libraries.getValue("tide").filter { it.book != MOBY }
        later { model.load() }
        goes("In the club")
        sheet(garden, "The Secret Garden")
        appears("You added it Dec 22")
    }

    @Test fun `is still open after the phone turned`() {
        open()
        sheet(moby, "Moby-Dick")
        turn.emulateSavedInstanceStateRestore()
        appears("Ana Reyes added it Dec 20")
        called("Close").press()
        goes("In the club")
        assertNull(link())
    }
}
