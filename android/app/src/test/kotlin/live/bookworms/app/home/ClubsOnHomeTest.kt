package live.bookworms.app.home

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.unit.dp
import java.time.LocalDateTime
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.runBlocking
import live.bookworms.app.clubs.OnClubs
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Invitation
import live.bookworms.app.data.ME
import live.bookworms.app.data.Me
import live.bookworms.app.data.MyClub
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.BookActions
import live.bookworms.app.library.row
import live.bookworms.app.shell.LocalPageRoom
import live.bookworms.app.stats.someStats
import live.bookworms.rules.ClubRole
import live.bookworms.rules.HomeOrder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Your clubs on Home, and what a new reader is told about them. */
class ClubsOnHomeTest : OnClubs() {
    private lateinit var home: HomeCards

    init {
        service.stats = someStats
        service.readers = emptyList()
        service.books = service.books + row("Persuasion", percent = 10.0, updated = "2026-11-01T10:00:00Z") + row("Circe", "want_to_read")
    }

    private fun show(ready: String = "Your clubs") {
        val actions = BookActions(service, yourBooks, notes) { "2026-12-31" }
        val start = GettingStarted(service, store, yourClubs, copies, ME, notes)
        home = HomeCards(service, copies, ME, notes)
        later { home.load() }
        onClubs {
            CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) {
                HomeScreen(
                    yourBooks, Me("Sam Reed", "sam"), home, actions, service::chapters, start, {}, {}, {}, {}, HomeFriends(activity, doors, {}) { time }, clubs, AlmostThere(service, copies, ME), {}, 0, { LocalDateTime.of(2026, 12, 31, 12, 0) }, next = {},
                ) { opened += it }
            }
        }
        until { home.known.value }
        appears(ready)
    }

    private fun heading(name: String) = page.onNode(isHeading() and hasText(name)).fetchSemanticsNode().positionInRoot
    private fun top(name: String) = heading(name).y
    private fun press(name: String) = page.onNode(hasClickAction() and (hasText(name) or hasContentDescription(name))).performSemanticsAction(SemanticsActions.OnClick)
    private fun more(count: Int) {
        service.clubs = service.clubs + (1..count).map { MyClub("c$it", "Club $it", ClubRole.Member, 3) }
    }

    @Test fun `they stand after what else you're reading and before what's next`() {
        show()
        assertTrue(top("Also reading") < top("Your clubs") && top("Your clubs") < top("Up next"))
        for (words in listOf("Tidewater", "Reading The Salt Road", "You 41%", "Quiet Pages")) assertTrue(words, has(says(words)))
        page.onNode(hasClickAction() and says("Reading The Salt Road")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("club tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `three at most, and the way to all of them`() {
        show()
        assertFalse("two are all there are", has(says("See all 2")))
        more(3)
        later { yourClubs.load(force = true) }
        appears("See all 5")
        assertTrue(has(says("Club 1")))
        assertFalse(has(says("Club 2")))
        press("See all 5")
        assertEquals(listOf("clubs"), opened)
    }

    @Test fun `in no club there's nothing of it`() {
        service.clubs = emptyList()
        show("Up next")
        until { yourClubs.lists.value != null }
        assertFalse(has(isHeading() and hasText("Your clubs")))
    }

    @Test fun `it goes where you put it, and away when it's switched off`() {
        service.home = HomeOrder.of(listOf("clubs", "current", "week"), emptyList())
        show()
        assertTrue(top("Your clubs") < page.onNode(hasText("Log progress")).fetchSemanticsNode().positionInRoot.y)
        service.home = HomeOrder.of(emptyList(), listOf("clubs"))
        later { home.load() }
        until { !has(isHeading() and hasText("Your clubs")) }
    }

    @Test fun `when only your clubs can't be asked, the card says that they may be old`() {
        show()
        service.before = { if (it == "myClubs") throw BackendError(500, "XX000", "no") }
        later { yourClubs.load(force = true) }
        appears("These may be out of date. Couldn't load your clubs.")
        assertTrue(has(says("Tidewater")))
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `from 600 wide they stand beside what else you're reading`() {
        show()
        assertEquals(top("Also reading"), top("Your clubs"), 1f)
        assertTrue(heading("Also reading").x < heading("Your clubs").x)
        assertTrue(top("Your clubs") < top("Up next"))
        page.everyTargetIsBigEnough()
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `without another book what's next takes that place`() {
        service.books = service.books.filter { it.book.title != "Persuasion" }
        show()
        assertEquals(top("Up next"), top("Your clubs"), 1f)
    }

    @Test @Config(qualifiers = "w600dp-h960dp-xhdpi")
    fun `without your numbers they stand beside the book`() {
        service.before = { if (it.startsWith("stats")) throw BackendError(500, "XX000", "no") }
        show()
        assertTrue(heading("Your clubs").x > page.onNode(hasText("Log progress")).fetchSemanticsNode().positionInRoot.x)
        assertTrue(top("Your clubs") < top("Also reading") && top("Also reading") < top("Up next"))
    }

    @Test @Config(qualifiers = "w1000dp-h800dp-xhdpi")
    fun `on a wide page they stand under your week, and the rest under the book`() {
        service.friendIds = emptyList()
        service.youAsked = emptyList()
        service.askedYou = emptyList()
        show()
        appears("Getting started")
        assertEquals("what's new for you is in the book's column, so your clubs start level with it", top("Getting started") > 0, true)
        assertTrue(heading("Getting started").x < heading("Your clubs").x)
        assertTrue("beside it, not under it", top("Your clubs") < top("Also reading"))
        assertTrue(top("Also reading") < top("Up next"))
    }

    // For a new reader

    private fun nobody() {
        service.friendIds = emptyList()
        service.youAsked = emptyList()
        service.askedYou = emptyList()
        service.clubs = emptyList()
    }

    @Test fun `a first day asks for a club too, in its place`() {
        nobody()
        service.books = emptyList()
        show("Getting started")
        val steps = listOf("Any format: paper, e-reader or audiobook.", "Got an invite code? Use Join with a code.", "Friends see what you're reading and can cheer you on.").map { page.onNode(hasText(it)).fetchSemanticsNode().positionInRoot.y }
        assertEquals(steps.sorted(), steps)
        press("Join or start a club")
        assertEquals(listOf("clubs"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `with a book and a friend the club is still to do, and then it's done`() {
        service.clubs = emptyList()
        show("Getting started")
        assertTrue(has(hasContentDescription("Add a book you're reading, done")) && has(hasContentDescription("Add a friend, done")))
        more(1)
        later { yourClubs.load(force = true) }
        goes("Getting started")
    }

    @Test fun `a club that's there is ticked off`() {
        nobody()
        more(1)
        show("Getting started")
        assertTrue(has(hasContentDescription("Join or start a club, done")))
        assertFalse(has(hasText("Got an invite code? Use Join with a code.")))
    }

    @Test fun `it waits until your clubs are known, and isn't guessed when nobody can say`() {
        nobody()
        val hold = CompletableDeferred<Unit>()
        service.before = {
            if (it == "myClubs") {
                hold.await()
                throw BackendError(500, "XX000", "no")
            }
        }
        show("Up next")
        until { store.lists.value != null }
        assertFalse(has(says("Getting started")))
        hold.complete(Unit)
        until { yourClubs.trouble.value != null }
        assertFalse(has(says("Getting started")))
    }

    @Test fun `after your first log it asks to bring a friend or a club, and starts one`() {
        nobody()
        service.invitation = Invitation(hasLogged = true, done = false)
        show("Reading's better together")
        assertTrue(has(hasText("Bring a friend or your whole club along. They can log however they read: paper, e-reader or audiobook.")))
        page.everyTargetIsBigEnough()
        press("Start a club")
        assertEquals(listOf("start"), opened)
    }

    @Test fun `who runs a club can invite people to the smallest`() {
        nobody()
        service.clubs = listOf(MyClub("big", "Big Readers", ClubRole.Owner, 9), MyClub("small", "Small Hours", ClubRole.Admin, 2), MyClub("tiny", "Two of Us", ClubRole.Member, 1))
        service.invitation = Invitation(hasLogged = true, done = false)
        show("Reading's better together")
        page.everyTargetIsBigEnough()
        press("Invite your club")
        assertEquals(listOf("invite to small"), opened)
        assertFalse(has(hasText("Start a club")))
        service.clubs = service.clubs.filter { it.id == "tiny" }
        later { yourClubs.load(force = true) }
        goes("Invite your club")
    }

    @Test fun `somebody in a club isn't asked to start one, and with a friend too nobody is asked anything`() {
        nobody()
        more(1)
        service.invitation = Invitation(hasLogged = true, done = false)
        show("Reading's better together")
        assertFalse(has(hasText("Start a club")))
        service.friendIds = listOf("ana")
        later { store.load(force = true) }
        goes("Reading's better together")
        assertFalse(has(says("Getting started")))
    }

    @Test fun `once all of it is there nothing more is asked for it`() {
        show()
        until { store.lists.value != null }
        val start = GettingStarted(service, store, yourClubs, copies, ME, notes)
        val before = service.asked.size
        runBlocking { start.load() }
        assertEquals(before, service.asked.size)
    }

    @Test @Config(qualifiers = "w411dp-h891dp-xhdpi", fontScale = 2f)
    fun `with large text everything is still there`() {
        more(3)
        show()
        assertTrue(has(says("See all 5")) && has(says("Reading The Salt Road")))
        page.everyTargetIsBigEnough()
    }
}
