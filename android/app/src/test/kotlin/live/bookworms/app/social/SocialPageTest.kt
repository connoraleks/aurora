package live.bookworms.app.social

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.getUnclippedBoundsInRoot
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
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import live.bookworms.app.clubs.withClubs
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.FriendLog
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.friends.COPPER
import live.bookworms.app.friends.NOON
import live.bookworms.app.friends.OnPeople
import live.bookworms.app.friends.before
import live.bookworms.app.friends.withActivity
import live.bookworms.app.friends.withLeague
import live.bookworms.app.friends.withLending
import live.bookworms.app.library.BookActions
import live.bookworms.rules.CheeredLog
import live.bookworms.rules.FriendBook
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

class SocialPageTest : OnPeople() {
    private var part by mutableStateOf(SocialPart.Friends)
    private var cheers by mutableStateOf(false)
    private val broken = BackendError(500, "XX000", "no")

    init {
        service.withClubs()
    }

    private fun show() = shows { SocialPage(part, { part = it }, activity, store, doors, covers = true, clubs, league, { opened += "league" }, between, buddies, loans, adding, messages, now = { time }, cheers = cheers, cheered = { cheers = false }) }
    private fun league(title: String) = page.onNode(hasClickAction() and hasText(title))
    private fun SemanticsNodeInteraction.place() = getUnclippedBoundsInRoot()
    private fun later(work: suspend () -> Unit) = page.runOnIdle { page.activity.lifecycleScope.launch { work() } }
    private fun faces() = page.onNode(hasScrollToNodeAction() and hasContentDescription("Your friends"))

    @Test fun `it opens on Friends, and the switch leads to clubs and messages`() {
        show()
        page.onNode(isHeading() and hasText("Social")).assertIsDisplayed()
        page.onNode(isSelectable() and hasText("Friends")).assertIsSelected()
        page.onNode(isSelectable() and hasText("Clubs")).performClick()
        appears("Tidewater")
        page.onNode(isSelectable() and hasText("Messages")).performClick()
        page.onNode(isHeading() and hasText("Messages")).assertIsDisplayed()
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

    @Test fun `holding a friend offers their page, a message, the book they're in and their guestbook`() {
        show()
        appears("18 min")
        for (choice in listOf("View profile", "Message", "View book", "Sign guestbook")) {
            called("Leo Park, reading Emma for 18 min").performSemanticsAction(SemanticsActions.OnLongClick)
            pick(choice)
        }
        assertEquals(listOf("person leo_reads", "write to leo", "book emma", "guestbook leo_reads"), opened)
    }

    @Test fun `a friend nothing is known of has no book to go to`() {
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

    @Test fun `under what waits for you stands how you do in the league, and leads there`() {
        service.withLeague()
        show()
        appears("League · 2nd of 3 this week")
        val row = league("League · 2nd of 3 this week").assert(hasText("120 points · A friend challenged you to a duel"))
        assertTrue(page.onNode(isHeading() and hasText("For you")).place().bottom <= row.place().top && row.place().bottom <= page.onNode(isHeading() and hasText("Activity")).place().top)
        page.everyTargetIsBigEnough()
        row.performClick()
        assertEquals(listOf("league"), opened)
        service.duels = emptyList()
        service.leagueJoined = false
        later { league.load(force = true) }
        appears("Join the weekly league, scored in pages read")
        league("League and duels").assertIsDisplayed()
    }

    @Test fun `it isn't there while it's asked, leads there also when it can't be, and a pull asks again`() {
        service.withLeague().duels = emptyList()
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it.startsWith("league")) {
                answer.await()
                throw lost
            }
        }
        show()
        appears("See all 2")
        appears("Activity")
        assertFalse(has(says("League")))
        answer.complete(Unit)
        appears("Connect to see the league")
        league("League and duels").performSemanticsAction(SemanticsActions.OnClick)
        until { opened == listOf("league") }
        service.before = {}
        page.onNode(hasScrollToNodeAction() and hasAnyAncestor(hasScrollToNodeAction()).not()).performTouchInput { swipeDown() }
        appears("League · 2nd of 3 this week")
    }

    private val lends = "Friends' lending shelf"

    @Test fun `over the league stands what friends would lend you, and leads there`() {
        service.withLending().withLeague()
        show()
        appears("1 you can borrow now")
        val row = league(lends).assert(hasText("1 you can borrow now"))
        to("League · 2nd of 3 this week")
        assertTrue(row.place().bottom <= league("League · 2nd of 3 this week").place().top)
        page.everyTargetIsBigEnough()
        row.performSemanticsAction(SemanticsActions.OnClick)
        until { opened == listOf("friends' lending") }
        service.friendsLend = emptyList()
        later { loans.loadShelf(force = true) }
        appears("Borrow paper books and comics")
    }

    @Test fun `that row isn't there while it's asked, leads there also when it can't be, and a pull asks again`() {
        service.withLending()
        val answer = CompletableDeferred<Unit>()
        service.before = {
            if (it == "friendsLending null") {
                answer.await()
                throw lost
            }
        }
        show()
        appears("Activity")
        assertFalse(has(says(lends)))
        answer.complete(Unit)
        appears("Connect to see the shelf")
        league(lends).performSemanticsAction(SemanticsActions.OnClick)
        until { opened == listOf("friends' lending") }
        service.before = { if (it == "friendsLending null") throw broken }
        later { loans.loadShelf(force = true) }
        appears("Couldn't load the shelf")
        service.before = {}
        page.onNode(hasScrollToNodeAction() and hasAnyAncestor(hasScrollToNodeAction()).not()).performTouchInput { swipeDown() }
        appears("1 you can borrow now")
    }

    @Test @Config(qualifiers = "w700dp-h900dp-xhdpi")
    fun `with room for two cards it stands under what waits for you, beside what your friends do`() {
        service.withLeague()
        show()
        appears("League · 2nd of 3 this week")
        val row = league("League · 2nd of 3 this week").place()
        val activity = page.onNode(isHeading() and hasText("Activity")).place()
        assertTrue(page.onNode(isHeading() and hasText("For you")).place().bottom <= row.top && row.right <= activity.left && activity.top < row.top)
    }

    @Test @Config(qualifiers = "w700dp-h900dp-xhdpi")
    fun `and over it with nothing that waits`() {
        service.withLeague().askedYou = emptyList()
        show()
        appears("League · 2nd of 3 this week")
        val row = league("League · 2nd of 3 this week").place()
        val activity = page.onNode(isHeading() and hasText("Activity")).place()
        assertTrue(row.bottom <= activity.top && row.right > activity.right)
    }

    @Test @Config(qualifiers = "w1000dp-h800dp-xhdpi")
    fun `on a wide page it's under your friends`() {
        service.withLeague()
        show()
        appears("League · 2nd of 3 this week")
        val row = league("League · 2nd of 3 this week").place()
        val activity = page.onNode(isHeading() and hasText("Activity")).place()
        assertTrue(faces().place().bottom <= row.top && row.right <= activity.left && activity.top < row.top)
    }

    private fun cheer(what: String) = page.onNode(hasClickAction() and hasText(what, substring = true))
    private fun many() {
        service.withActivity()
        // Ten newer lines before the cheer.
        service.friendsLogs = List(10) { FriendLog("ana", FriendBook("b$it", "Book $it"), 10.0, before(1L + it), 100L + it) }
    }

    @Test fun `a cheer on Home leads to the newest of them, also when it's under the first lines, and it's lit for a moment`() {
        many()
        cheers = true
        show()
        appears("Leo cheered your progress in Emma")
        until { !cheers }
        cheer("Leo cheered your progress in Emma").assertIsDisplayed()
        appears("Show less")
        page.mainClock.autoAdvance = false
        fun colors() = cheer("Leo cheered your progress in Emma").captureToImage().toPixelMap().run { this[width - 2, height - 2] }
        val lit = colors()
        page.mainClock.advanceTimeBy(4_000)
        assertNotEquals(lit, colors())
    }

    @Test fun `one that came since the feed was asked for is asked for first`() {
        service.withActivity()
        val newest = service.cheersGot.first().copy(from = service.somebody("ana"), at = before(1), log = CheeredLog(78, 41.0, COPPER))
        show()
        appears("Leo cheered your progress in Emma")
        service.cheersGot = listOf(newest) + service.cheersGot
        CoroutineScope(Dispatchers.Main).launch { activity.loadHome() }
        until { activity.home.value.cheers.size == 3 }
        cheers = true
        appears("Ana cheered your progress in The Copper Orchard")
        until { !cheers }
    }

    @Test fun `with the cheer gone it only leads to what your friends do`() {
        service.withActivity()
        service.cheersGot = emptyList()
        cheers = true
        show()
        appears("saved 2 quotes")
        until { !cheers }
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
