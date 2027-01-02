package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.isPopup
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCard
import live.bookworms.app.data.ClubRound
import live.bookworms.app.data.NextMeeting
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.row
import live.bookworms.app.social.SocialPage
import live.bookworms.app.social.SocialPart
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubWords
import live.bookworms.rules.MeetingTimes
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** Your clubs, under Social. */
class ClubsPartTest : OnClubs() {
    private fun show() = onClubs { SocialPage(SocialPart.Clubs, {}, activity, store, doors, covers = true, clubs, league, {}, between, buddies, loans, adding, messages, now = { time }) }
    private fun card(name: String) = page.onNode(hasClickAction() and hasText(name) and hasText("eeting", substring = true))
    private val meets get() = MeetingTimes.text("2027-01-07T19:00:00+00:00", ZoneId.systemDefault().id)

    @Test fun `a card says what its club reads, when it meets, and where you all are`() {
        show()
        appears("Tidewater")
        for (words in listOf("Owner", "Reading The Salt Road", "Next meeting $meets", "You 41%", "Club average 51%", "3 new comments")) assertTrue(words, has(says(words)))
        to("Quiet Pages")
        assertTrue(has(hasText("NO BOOK YET")) && has(says("Nothing picked yet. 2 members.")) && has(says("No meeting scheduled")))
        page.everyTargetIsBigEnough()
    }

    @Test fun `the top counts them and says when the next meeting is`() {
        show()
        appears("2 clubs · next meeting $meets")
        assertTrue(has(isHeading() and hasText("Your clubs")))
        assertTrue(has(says("Read together, meet up, and talk it over without spoilers.")))
    }

    @Test fun `a meeting that's over isn't the next one`() {
        service.clubCards = mapOf("tide" to service.clubCards.getValue("tide").copy(meeting = NextMeeting("m", "2026-12-30T19:00:00+00:00", "UTC")))
        show()
        appears("2 clubs")
        assertFalse(has(says("next meeting")))
    }

    @Test fun `a tap opens the club`() {
        show()
        appears("Tidewater")
        to("Tidewater").performClick()
        assertEquals(listOf("club tide"), opened)
    }

    @Test fun `your own library says where you are, also after a log`() {
        service.books = service.books.map { it.copy(percent = 55.0) }
        show()
        appears("You 55%")
        assertFalse(has(says("You 41%")))
    }

    @Test fun `a book you finished, and one you haven't started`() {
        service.books = service.books.map { it.copy(status = "finished", percent = 80.0) }
        show()
        appears("You finished")
        service.books = emptyList()
        later { yourBooks.refresh() }
        appears("You haven't started")
    }

    @Test fun `holding a card and its button offer the same`() {
        show()
        appears("You 41%")
        to("Tidewater").performSemanticsAction(SemanticsActions.OnLongClick)
        for (choice in listOf("View club", "View book", "Discussion", "Next meeting", "Log progress")) assertTrue(choice, has(hasText(choice)))
        pick("View book")
        for (choice in listOf("View club", "Discussion", "Next meeting", "Log progress")) {
            to("More options for Tidewater").performClick()
            pick(choice)
        }
        assertEquals(listOf("book salt", "club tide", "talk of tide about cb-salt", "meeting m-1 of tide", "log salt"), opened)
    }

    @Test fun `what's new is one tap away`() {
        show()
        appears("3 new comments")
        button("Discussion").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("talk of tide about cb-salt"), opened)
        later { yourClubs.seen("cb-salt") }
        appears("No new comments")
        button("Discussion").assertExists()
    }

    @Test fun `the menu of a club you run invites people, with a book or without`() {
        show()
        appears("You 41%")
        to("More options for Tidewater").performClick()
        pick("Invite people")
        to("More options for Quiet Pages").performClick()
        assertFalse(has(hasText("Invite people")))
        pick("View club")
        assertEquals(listOf("invite to tide", "club quiet"), opened)
    }

    @Test fun `a book you don't have can be started, and says when that failed`() {
        service.books = listOf(row("Emma"))
        started = Outcome.Failed("Couldn't add The Salt Road.")
        show()
        appears("You haven't started")
        to("More options for Tidewater").performClick()
        assertFalse(has(hasText("Log progress")))
        pick("Start reading")
        until { opened == listOf("read salt", "Couldn't add The Salt Road.") }
    }

    @Test fun `one you finished offers neither, and no book has only the club`() {
        service.books = service.books.map { it.copy(status = "finished") }
        show()
        appears("You finished")
        to("More options for Tidewater").performClick()
        assertFalse(has(hasText("Log progress")) || has(hasText("Start reading")))
        pick("View club")
        to("More options for Quiet Pages").performClick()
        assertFalse(has(hasText("View book")) || has(hasText("Discussion") and hasAnyAncestor(isPopup())) || has(hasText("Next meeting")))
        pick("View club")
        assertEquals(listOf("club tide", "club quiet"), opened)
    }

    @Test fun `an open round says how far it is`() {
        service.clubCards += "quiet" to ClubCard("quiet", round = ClubRound(voting = true, nominations = 3))
        show()
        appears("Tidewater")
        to("Voting is open: 3 nominations")
        button("Vote").performSemanticsAction(SemanticsActions.OnClick)
        to("More options for Quiet Pages").performClick()
        pick("Vote")
        assertEquals(listOf("vote of quiet", "vote of quiet"), opened)
        service.clubCards += "quiet" to ClubCard("quiet", round = ClubRound(voting = false, nominations = 0))
        later { yourClubs.load(force = true) }
        appears("Nominate")
        page.everyTargetIsBigEnough()
    }

    @Test fun `with a book its round is in the menu, before the next meeting`() {
        service.clubCards += "tide" to service.clubCards.getValue("tide").copy(round = ClubRound(voting = false, nominations = 2))
        show()
        appears("You 41%")
        assertFalse(has(hasText("Nominate")))
        to("More options for Tidewater").performClick()
        fun at(words: String) = page.onNode(hasText(words) and hasClickAction() and hasAnyAncestor(isPopup())).fetchSemanticsNode().positionInRoot.y
        assertTrue(at("Discussion") < at("Nominate") && at("Nominate") < at("Next meeting"))
        pick("Nominate")
        assertEquals(listOf("vote of tide"), opened)
    }

    @Test fun `what isn't known of a club isn't made up`() {
        service.before = { if (it == "clubCards") throw BackendError(500, "XX000", "no") }
        show()
        appears("Tidewater")
        assertFalse(has(hasText("NO BOOK YET")) || has(says("No meeting scheduled")))
        assertTrue(has(says("4 members")))
        assertTrue(has(says("out of date")) || has(says("Couldn't")))
    }

    @Test fun `without a club, starting one comes first`() {
        service.clubs = emptyList()
        service.clubCards = emptyMap()
        service.invitations = emptyList()
        show()
        appears("You're not in any clubs yet")
        assertTrue(has(says("Start one for your friends, or join with an invite someone sent you.")))
        assertTrue(has(says("Clubs you start or join show up here, with each one's book and next meeting.")))
        assertTrue(button("Start a club").fetchSemanticsNode().boundsInRoot.top < page.onNode(hasText("You're not in any clubs yet")).fetchSemanticsNode().boundsInRoot.top)
        button("Start a club").performClick()
        button("Join with a code").performClick()
        assertEquals(listOf("start", "join"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `with clubs, starting another comes after them`() {
        show()
        appears("Tidewater")
        to("Got an invite link? Opening it takes you straight to the club.")
        button("Join with a code").performClick()
        assertEquals(listOf("join"), opened)
    }

    @Test fun `an invitation says who asked, and yes opens the club`() {
        show()
        appears("You're invited")
        assertTrue(has(says("Moss & Ink")) && has(says("Leo Park invited you · 5 members · reading Rebecca")) && has(says("Gothic, mostly.")))
        val gate = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("answerInvitation")) gate.await() }
        button("Join").performClick()
        button("Decline").assertIsNotEnabled()
        assertTrue(opened.isEmpty())
        gate.complete(Unit)
        until { opened == listOf("club moss") }
        goes("You're invited")
    }

    @Test fun `no goes, and can be taken back`() {
        show()
        appears("You're invited")
        button("Decline").performClick()
        goes("You're invited")
        until { notes.now.value?.text == ClubWords.declined("Moss & Ink") }
        assertTrue(opened.isEmpty())
        page.runOnIdle { notes.undo() }
        appears("You're invited")
    }

    @Test fun `several are counted, and one that's gone says so`() {
        service.invitations += service.invitations.map { it.copy(id = "i-two", clubId = "two", club = "Second Shelf", book = null, inviter = null) }
        show()
        appears("2 invites")
        service.invitations = emptyList()
        page.onAllNodes(hasClickAction() and hasText("Join"))[0].performClick()
        appears(ClubWords.INVITE_GONE)
    }

    @Test fun `when they can't be asked it says so, and can be tried again`() {
        service.before = { throw lost }
        show()
        appears("You're not connected. Connect to see your clubs.")
        service.before = {}
        button("Try again").performClick()
        appears("Tidewater")
    }

    @Test fun `without a connection the last ones stay, and say how old they are`() {
        show()
        appears("Tidewater")
        service.before = { if (it == "myClubs") throw BackendError(500, "XX000", "no") }
        later { clubs.load(force = true) }
        until { yourClubs.trouble.value != null }
        assertTrue(has(says("Tidewater")))
        assertTrue(has(says("clubs")))
    }

    @Test fun `with an emblem it's there, small`() {
        service.clubs = service.clubs.map { it.copy(look = ClubLook(Bookplate(PlateFrame.entries.first(), PlateInk.entries.first(), PlateMotif.Feather, "TW"))) }
        show()
        appears("Tidewater")
        // The name beside it says whose it is.
        assertFalse(has(says("emblem")))
    }

    @Config(qualifiers = "w900dp-h700dp-xhdpi")
    @Test fun `with room your clubs stand beside the rest`() {
        show()
        appears("Tidewater")
        val start = button("Start a club").fetchSemanticsNode().boundsInRoot
        val card = card("Tidewater").fetchSemanticsNode().boundsInRoot
        assertTrue(card.left > start.right)
        page.everyTargetIsBigEnough()
    }

    @Config(qualifiers = "w700dp-h900dp-xhdpi")
    @Test fun `on a wider phone two stand in a row, and one alone takes all of it`() {
        show()
        appears("Tidewater")
        assertEquals(card("Tidewater").fetchSemanticsNode().boundsInRoot.top, card("Quiet Pages").fetchSemanticsNode().boundsInRoot.top, 1f)
        val half = card("Tidewater").fetchSemanticsNode().boundsInRoot.width
        service.clubs = service.clubs.take(1)
        later { clubs.load(force = true) }
        until { card("Tidewater").fetchSemanticsNode().boundsInRoot.width > half * 1.8f }
    }

    @Config(qualifiers = "w411dp-h891dp-xhdpi", fontScale = 2f)
    @Test fun `with large text everything is still there`() {
        show()
        appears("Your clubs")
        for (words in listOf("You're invited", "Reading The Salt Road", "Club average 51%", "Start a club")) to(words)
        page.everyTargetIsBigEnough()
    }

    @Test fun `offline, an answer says so`() {
        show()
        appears("You're invited")
        service.before = { throw lost }
        button("Decline").performClick()
        appears("You're offline.")
        button("OK").performClick()
        assertTrue(has(says("Moss & Ink")))
    }
}
