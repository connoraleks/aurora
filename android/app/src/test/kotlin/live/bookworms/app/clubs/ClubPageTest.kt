package live.bookworms.app.clubs

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isHeading
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.dp
import java.time.ZoneOffset
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubBook
import live.bookworms.app.data.ClubMember
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ME
import live.bookworms.app.data.Rsvp
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.row
import live.bookworms.rules.Bookplate
import live.bookworms.rules.ClubLook
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRole
import live.bookworms.rules.ClubTab
import live.bookworms.rules.Coming
import live.bookworms.rules.Person
import live.bookworms.rules.PlateFrame
import live.bookworms.rules.PlateInk
import live.bookworms.rules.PlateMotif
import live.bookworms.rules.Race
import live.bookworms.rules.SpaceBook
import live.bookworms.rules.VoteStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** A club's own page. */
class ClubPageTest : OnClubs() {
    private var id = "tide"
    private val model by lazy { ClubModel(service, yourClubs, copies, ME, id) { ZoneOffset.UTC } }

    private val reads by lazy { ClubReads(service, yourClubs, model, id, notes) { "2026-12-31" } }

    private fun show(club: String = "tide") {
        id = club
        onClubs { ClubPage(model, reads, meetings, yourBooks, ME, clubDoors, { time }) { opened += "back" } }
    }

    private val meetings by lazy { MeetingsModel(service, model, yourClubs, store, id, ME, notes) { time } }

    @Test fun `the day it meets is the phone's, as in the book's card`() {
        service.withMeetings()
        service.meetings = service.meetings.map { if (it.id == "m-1") it.copy(at = "2027-01-08T04:00:00+00:00", ends = null) else it }
        show()
        until { has(hasText("Meetings") and hasText("Jan 8")) }
    }

    private fun finishBy(day: String?) = tide { club -> club.copy(books = club.books.map { it.copy(finishBy = day) }) }

    private fun tide(change: (Club) -> Club) {
        service.clubPages += "tide" to change(service.clubPages.getValue("tide"))
    }

    private fun way(title: String) = page.onNode(hasClickAction() and hasText(title))
    private fun SemanticsNodeInteraction.top() = fetchSemanticsNode().positionInRoot.y
    private fun SemanticsNodeInteraction.spoken() = fetchSemanticsNode().config[SemanticsProperties.ContentDescription].single().replace('\u00A0', ' ')
    private fun top(words: String) = page.onNode(hasText(words)).top()

    private fun at(words: String) = page.onNode(hasText(words)).fetchSemanticsNode().boundsInRoot

    @Test fun `it says what the club reads, where everyone is, and what it has read`() {
        show()
        appears("The Salt Road")
        assertTrue(has(isHeading() and hasText("Tidewater")))
        assertTrue(has(hasText("Ines Duarte")))
        assertTrue("the line for whoever can't see it", has(hasContentDescription("Ana Reyes 71%, You 41%, Leo Park 12%")))
        assertTrue(has(hasText("You're at 41% · Ana Reyes leads at 71%")))
        turnTo(ClubTab.Shelf)
        for (number in listOf("3 club books done", "124 books read", "21 in common", "17 days together")) assertTrue(number, has(hasContentDescription(number)))
        page.everyTargetIsBigEnough()
    }

    private fun meeting() = page.onNode(hasClickAction() and says("Next meeting"))

    @Test fun `the next meeting is in the book's card, and asks there whether you come until you said`() {
        service.withMeetings()
        show()
        appears("Next meeting")
        val said = "Next meeting, Thu, Jan 7, 7:00 PM UTC, Chapters 1 to 9 · The Anchor, back room · 1 going · 1 maybe"
        assertEquals(said, meeting().spoken())
        assertEquals("when it is comes first", AT_SEVEN, meeting().fetchSemanticsNode().config[SemanticsProperties.Text].first().text)
        assertTrue("under the book", top("Discussion") < meeting().top() && meeting().top() < way("Meetings").top())
        assertFalse("only the next one", has(says("Book club")))
        for (answer in listOf("Going", "Maybe", "Can't make it")) assertTrue(answer, has(hasText(answer) and hasClickAction()))
        page.everyTargetIsBigEnough()
        button("Going").performSemanticsAction(SemanticsActions.OnClick)
        until { service.meetings.first { it.id == "m-1" }.answerOf(ME) == Coming.Going }
        until { meeting().spoken() == said.replace("1 going", "2 going") + ", Going" }
        assertFalse("it has asked", has(hasText("Maybe") and hasClickAction()))
        assertTrue(meeting().fetchSemanticsNode().config[SemanticsProperties.Text].any { it.text == "Going" })
        meeting().performSemanticsAction(SemanticsActions.OnClick)
        way("Meetings").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("meeting m-1 of tide", "meetings of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `also where no book is picked yet`() {
        service.withMeetings()
        tide { it.copy(books = emptyList()) }
        show()
        appears("No book picked yet")
        assertTrue(has(hasClickAction() and says("Next meeting, ")))
    }

    @Test fun `without a meeting only the way to them is there`() {
        service.meetings = emptyList()
        show()
        appears("None yet")
        assertFalse(has(says("Next meeting")))
        page.onNode(hasText("Meetings") and hasText("None yet")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("meetings of tide"), opened)
    }

    @Test fun `meetings that couldn't be asked aren't none`() {
        service.before = { if (it.startsWith("comingMeetings")) throw BackendError(500, "XX000", "no") }
        show()
        appears("Meetings")
        until { service.asked.any { it.startsWith("comingMeetings") } }
        assertFalse(has(hasText("None yet")) || has(says("Next meeting")))
    }

    @Test fun `its members with where they are, and what they are in it`() {
        show()
        appears("Tidewater")
        turnTo(ClubTab.Members)
        for (line in listOf("At 41%", "At 71%", "At 12%", "Founder", "Admin", "Joined December 2026")) assertTrue(line, has(hasText(line)))
        assertTrue(has(hasText("Former member")))
        page.onNode(hasText("Leo Park") and hasText("At 12%")).performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(isHeading() and hasText("4 members")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("person leo_reads", "people of tide"), opened)
        assertFalse("nobody to go to", page.onNode(hasText("Former member")).fetchSemanticsNode().config.contains(SemanticsActions.OnClick))
        assertFalse("all of them are there", has(hasText("All 4 members")))
        assertTrue("what the club says of itself", top("4 members") < top("Sea stories, once a month.") && top("Sea stories, once a month.") < top("Leo Park"))
    }

    @Test fun `who read most this week is on the way to the leaderboard`() {
        show()
        appears("Tidewater")
        turnTo(ClubTab.Members)
        appears("Ana Reyes read on 5 days this week")
        way("Leaderboard").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("people of tide"), opened)
        service.weeks = mapOf("tide" to listOf(Race.Week("gone", 7, 1, 9), Race.Week(ME, 1, 1, 1)))
        later { model.loadBoard() }
        appears("You read on 1 day this week")
        service.weeks = emptyMap()
        later { model.loadBoard() }
        appears("Nobody has read yet this week")
        page.everyTargetIsBigEnough()
    }

    @Test fun `who read most couldn't be asked, and the row says nothing of it`() {
        service.before = { if (it.startsWith("clubWeeks")) throw BackendError(500, "XX000", "no") }
        show()
        appears("Tidewater")
        turnTo(ClubTab.Members)
        assertEquals(listOf("Leaderboard"), way("Leaderboard").fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text })
        assertFalse(has(says("out of date")))
    }

    @Test fun `who led last time isn't this week's leader once it can't be asked`() {
        show()
        appears("Tidewater")
        turnTo(ClubTab.Members)
        appears("Ana Reyes read on 5 days this week")
        service.before = { if (it.startsWith("clubWeeks")) throw BackendError(500, "XX000", "no") }
        later { model.loadBoard() }
        goes("Ana Reyes read on 5 days this week")
        assertEquals(listOf("Leaderboard"), way("Leaderboard").fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text })
        way("Leaderboard").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("people of tide"), opened)
    }

    @Test fun `who runs it can invite people from here`() {
        show()
        appears("Tidewater")
        turnTo(ClubTab.Members)
        button("Invite").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("invite to tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `a member can't invite anybody`() {
        tide { it.copy(role = ClubRole.Member) }
        show()
        appears("Tidewater")
        turnTo(ClubTab.Members)
        assertTrue(has(hasText("Founder")))
        assertFalse(has(hasText("Invite")))
        called("Club settings").performClick()
        assertEquals(listOf("settings of tide"), opened)
    }

    @Test fun `reports that wait, for who runs it`() {
        service.withReports()
        show()
        appears("4 reports to look at")
        page.onNode(hasText("4 reports to look at")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("reports of tide"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `with none waiting there's no row, and a member never has one`() {
        show()
        appears("Set a date")
        assertFalse(has(hasText("Reports")))
        service.withReports()
        tide { it.copy(role = ClubRole.Member) }
        later { model.load() }
        goes("Set a date")
        assertFalse(has(says("to look at")))
    }

    @Test fun `twelve of a larger club, and the way to all of them`() {
        tide { it.copy(members = it.members + (1..11).map { n -> ClubMember("m$n", ClubRole.Member, "2026-12-20T10:00:00+00:00", Person("m$n", "m$n", "Reader $n")) }) }
        show()
        appears("Tidewater")
        turnTo(ClubTab.Members)
        appears("Reader 8")
        assertFalse(has(hasText("Reader 9")))
        page.onNode(hasText("All 15 members")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("people of tide"), opened)
    }

    @Test fun `what you log moves all three at once, before the club is asked again`() {
        show()
        appears("You're at 41% · Ana Reyes leads at 71%")
        service.before = { if (it.startsWith("club")) throw BackendError(null, "offline", "") }
        service.books = service.books.map { it.copy(percent = 80.0) }
        later { yourBooks.refresh() }
        appears("You're in the lead at 80%")
        assertTrue(has(hasContentDescription("You 80%, Ana Reyes 71%, Leo Park 12%")))
        assertFalse(has(says("41%")))
        turnTo(ClubTab.Members)
        assertTrue(has(hasText("At 80%")))
        assertFalse(has(says("41%")))
    }

    private fun talk() = page.onNode(hasClickAction() and hasText("Discussion"))

    @Test fun `the discussion is one tap from the book, and says what's new`() {
        service.fresh = mapOf("cb-salt" to 3)
        show()
        appears("3 new")
        page.onNode(hasText("Discussion") and hasText("3 new")).performClick()
        assertEquals(listOf("talk of tide about cb-salt"), opened)
        later { model.seen("cb-salt") }
        goes("3 new")
        talk().assertExists()
        page.everyTargetIsBigEnough()
    }

    private val standing = "You're at 41% · Ana Reyes leads at 71%"

    @Test fun `what's new about the books it finished is on the way to them`() {
        service.fresh = mapOf("cb-salt" to 1, "cb-Emma" to 2, "cb-Ulysses" to 4)
        show()
        appears("6 new")
        assertTrue(has(hasText(standing) and hasText("6 new")))
        assertTrue(has(hasText("Discussion") and hasText("1 new")))
        assertFalse("once is enough", has(hasText("3 finished") and hasText("6 new")))
    }

    @Test fun `and on the row to its books where that line can't be`() {
        service.fresh = mapOf("cb-Emma" to 2, "cb-Ulysses" to 4)
        service.before = { if (it.startsWith("clubPlaces")) throw BackendError(500, "XX000", "no") }
        show()
        appears("6 new")
        assertTrue(has(hasText("Books") and hasText("3 finished") and hasText("6 new")))
    }

    @Test fun `what there is to do stands in rows, with where each is`() {
        service.withPolls().withWishes().withReports().withVote(VoteStatus.Voting)
        service.withMeetings()
        service.libraries = FakeBackend().withLibrary().libraries
        show()
        appears("2 open")
        val rows = listOf("Reports" to "4 reports to look at", "Vote" to "Voting is open", "Books" to "3 finished", "Meetings" to "Jan 7", "Polls" to "2 open")
        for ((title, status) in rows) assertTrue(title, has(hasClickAction() and hasText(title) and hasText(status)))
        val tops = rows.map { way(it.first).top() }
        assertEquals("in this order", tops.sorted(), tops)
        assertEquals("each across the card", 1, rows.map { way(it.first).fetchSemanticsNode().boundsInRoot.run { left to right } }.distinct().size)
        for ((title) in rows) way(title).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("reports of tide", "vote of tide", "books of tide", "meetings of tide", "polls of tide"), opened)
        for (elsewhere in listOf("Library", "Wishlists")) assertFalse(elsewhere, has(says(elsewhere)))
        page.everyTargetIsBigEnough()
    }

    @Test fun `how many reports there are is said once`() {
        service.withReports()
        show()
        appears("4 reports to look at")
        assertEquals(listOf("Reports", "4 reports to look at"), way("Reports").fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text })
        assertEquals("and seen on its badge", 1, page.onAllNodes(hasText("4"), useUnmergedTree = true).fetchSemanticsNodes().size)
    }

    @Test fun `the vote's says how far it is, and when it's your turn`() {
        service.withVote(VoteStatus.Voting)
        show()
        appears("Voting is open")
        assertTrue(has(hasText("Vote") and hasText("Voting is open") and hasText("Your turn")))
        service.withVote(VoteStatus.Voting, listOf("n-hild"))
        later { model.load() }
        goes("Your turn")
        // You have one in it already.
        service.withVote(VoteStatus.Nominating)
        later { model.load() }
        appears("Nominations open")
        assertFalse(has(says("Your turn")))
        service.votes += "tide" to service.votes.getValue("tide").map { it.copy(nominations = it.nominations.filter { one -> one.byId != ME }) }
        later { model.load() }
        appears("Your turn")
    }

    @Test fun `with nothing there yet they say so`() {
        show()
        appears("None open")
        assertTrue(has(hasText("Vote") and hasText("None open")) && has(hasText("Polls") and hasText("None open")))
    }

    @Test fun `what couldn't be asked has no words, and opens all the same`() {
        service.withPolls()
        service.before = { if (listOf("openPolls", "roundTurn").any(it::startsWith)) throw BackendError(500, "XX000", "no") }
        show()
        appears("3 finished")
        for (title in listOf("Vote", "Polls")) assertEquals(listOf(title), way(title).fetchSemanticsNode().config[SemanticsProperties.Text].map { it.text })
        way("Polls").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("polls of tide"), opened)
        assertFalse("the club itself isn't out of date for it", has(says("out of date")))
    }

    @GraphicsMode(GraphicsMode.Mode.NATIVE)
    @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f)
    @Test fun `in the largest type on the narrowest phone all of its words are there`() {
        service.withPolls().withVote(VoteStatus.Voting)
        service.withMeetings()
        service.meetings = service.meetings.map { if (it.id == "m-1") it.copy(rsvps = it.rsvps + Rsvp(ME, Coming.No)) else it }
        show()
        appears("2 open")
        for (words in listOf("Voting is open", "Your turn", "Meetings", "3 finished", "Can't make it", AT_SEVEN)) page.onAllNodes(hasText(words), useUnmergedTree = true).onFirst().let { node ->
            val lines = mutableListOf<TextLayoutResult>()
            node.performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(lines) }
            assertFalse(words, lines.single().run { isLineEllipsized(lineCount - 1) })
        }
        page.everyTargetIsBigEnough()
    }

    @Test fun `it's there also before you have the book, and without anything new says only that`() {
        service.books = listOf(row("Emma"))
        show()
        appears("Start reading")
        talk().assertExists()
        assertFalse(has(says(" new")))
    }

    @Test fun `log progress is for the book you have`() {
        show()
        appears("Log progress")
        assertFalse(has(hasText("Start reading")))
        button("Log progress").performClick()
        assertEquals(listOf("log salt"), opened)
    }

    @Test fun `one you don't have can be started, once, and says when that failed`() {
        service.books = listOf(row("Emma"))
        started = Outcome.Failed("Couldn't add The Salt Road.")
        show()
        appears("Start reading")
        assertFalse(has(hasText("Log progress")))
        assertTrue("you have no place in it", has(hasContentDescription("Ana Reyes 71%, Leo Park 12%")) && has(hasText("Ana Reyes leads at 71%")))
        button("Start reading").performClick()
        appears("Couldn't add The Salt Road.")
        assertEquals(listOf("read salt"), opened)
    }

    @Test fun `one you finished asks for nothing`() {
        service.books = service.books.map { it.copy(status = "finished", percent = 90.0) }
        show()
        appears("You've finished")
        assertFalse(has(hasText("Log progress")) || has(hasText("Start reading")))
        talk().assertExists()
        assertTrue(has(hasContentDescription("You finished, Ana Reyes 71%, Leo Park 12%")))
        turnTo(ClubTab.Members)
        assertTrue(has(hasText("Finished The Salt Road")))
    }

    @Test fun `the book opens from its name and its cover`() {
        show()
        appears("The Salt Road")
        page.onNode(isHeading() and hasText("The Salt Road")).performSemanticsAction(SemanticsActions.OnClick)
        val name = at("The Salt Road")
        page.onNode(isHeading() and hasText("The Salt Road")).performTouchInput { click(Offset(-with(density) { 50f * density }, height / 2f)) }
        assertTrue(name.width > 0)
        assertEquals(listOf("book salt", "book salt"), opened)
    }

    @Test fun `nobody began it, and nobody knows whether anybody did`() {
        service.places = emptyMap()
        service.books = listOf(row("Emma"))
        show()
        appears("Nobody has logged progress yet")
        assertFalse(has(says("0%")))
    }

    @Test fun `places that can't be asked aren't said to be none`() {
        service.books = listOf(row("Emma"))
        service.before = { if (it.startsWith("clubPlaces")) throw BackendError(500, "XX000", "no") }
        show()
        appears("The Salt Road")
        assertFalse(has(hasText("Nobody has logged progress yet")))
        assertTrue(has(says("out of date")))
        turnTo(ClubTab.Members)
        assertTrue("your numbers here would be made up", has(hasText("Leo Park")) && !has(says("0%")))
    }

    @Test fun `somebody who doesn't let you see their reading has no place and no numbers`() {
        service.places = mapOf("cb-salt" to listOf(ClubPlace(ME, 41.0), ClubPlace("ana", 71.4)))
        service.rooms = service.rooms.mapValues { (_, room) -> room.copy(members = room.members - "leo") }
        show()
        appears("You're at 41%")
        assertTrue(has(hasContentDescription("Ana Reyes 71%, You 41%")))
        turnTo(ClubTab.Members)
        assertTrue(has(hasText("Leo Park") and hasText("Joined December 2026")))
        assertFalse(has(says("0%")))
    }

    @Test fun `without a book it says who picks one`() {
        show("quiet")
        appears("No book picked yet")
        assertTrue(has(hasText("An admin will pick the next read.")))
        service.clubs = service.clubs.map { it.copy(role = ClubRole.Admin) }
        later { model.load() }
        appears("Choose the club's next read, or put a few up next.")
    }

    @Test fun `who runs it changes the day to finish by from under the book's name`() {
        finishBy("2027-01-08")
        show()
        appears("by Jan 8 · 8 days left")
        called("Finish The Salt Road by Jan 8 · 8 days left. Change the date").performSemanticsAction(SemanticsActions.OnClick)
        appears("Club finish date")
        turn.emulateSavedInstanceStateRestore()
        appears("Remove the date")
        button("Remove the date").performClick()
        goes("Club finish date")
        assertEquals(listOf("setClubFinishDay cb-salt null"), service.asked.filter { it.startsWith("setClubFinishDay") })
        appears("Set a date")
        called("Set a date to finish The Salt Road by").performSemanticsAction(SemanticsActions.OnClick)
        appears("Finish by: Jan 28, 2027")
        button("Save").performClick()
        appears("by Jan 28 · 28 days left")
        page.everyTargetIsBigEnough()
    }

    @Test fun `a member reads the day, and nothing where there's none`() {
        finishBy("2026-12-31")
        tide { it.copy(role = ClubRole.Member) }
        show()
        appears("by Dec 31 · today")
        assertFalse(page.onNode(hasText("by Dec 31 · today")).fetchSemanticsNode().config.contains(SemanticsActions.OnClick))
        finishBy(null)
        later { model.load() }
        goes("by Dec 31 · today")
        assertFalse(has(hasText("Set a date")))
    }

    @Test fun `the day's sheet goes when you don't run the club anymore`() {
        show()
        appears("Set a date")
        called("Set a date to finish The Salt Road by").performSemanticsAction(SemanticsActions.OnClick)
        appears("Club finish date")
        tide { it.copy(role = ClubRole.Member) }
        later { model.load() }
        goes("Club finish date")
    }

    @Test fun `where everyone is leads to the club's books, and so does their own row`() {
        show()
        appears("You're at 41% · Ana Reyes leads at 71%")
        page.onNode(hasText("You're at 41% · Ana Reyes leads at 71%")).performSemanticsAction(SemanticsActions.OnClick)
        page.onNode(hasText("Books") and hasText("3 finished")).performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("books of tide", "books of tide"), opened)
    }

    @Test fun `the row to its books says what's next`() {
        tide { it.copy(books = it.books + ClubBook("cb-next", SpaceBook("circe", "Circe"), current = false), finished = emptyList()) }
        show()
        appears("Up next")
        assertTrue(has(hasClickAction() and hasText("Up next") and hasText("Circe")))
        assertFalse(has(hasText("Books")))
    }

    @Test fun `without a book the line in its card leads to those it finished, with what's new there`() {
        service.fresh = mapOf("cb-Emma" to 2)
        tide { it.copy(books = emptyList()) }
        show()
        appears("No book picked yet")
        assertTrue(has(hasText("3 finished") and hasText("2 new") and !hasText("Books")))
        assertFalse(has(hasText("Books") and hasText("2 new")))
    }

    @Test fun `who runs it chooses a book where there's none`() {
        show("quiet")
        appears("No book picked yet")
        assertFalse(has(hasText("Discussion")))
        assertFalse(has(hasText("Choose a book")))
        assertTrue(has(hasText("Books") and hasText("Up next and past books")))
        page.onNode(hasClickAction() and hasText("Up next and past books") and !hasText("Books")).performSemanticsAction(SemanticsActions.OnClick)
        service.clubs = service.clubs.map { it.copy(role = ClubRole.Admin) }
        later { model.load() }
        appears("Choose a book")
        button("Choose a book").performSemanticsAction(SemanticsActions.OnClick)
        assertEquals(listOf("books of quiet", "choose for quiet now"), opened)
        page.everyTargetIsBigEnough()
    }

    @Test fun `its emblem and motto, once it has them`() {
        tide { it.copy(look = ClubLook(Bookplate(PlateFrame.entries.first(), PlateInk.entries.first(), PlateMotif.Feather, "TW"), "One more chapter", "#2f6f8f")) }
        show()
        appears("One more chapter")
        assertTrue(has(says("Tidewater's emblem: ")))
    }

    @Test fun `it was gone before you came`() {
        service.clubs = emptyList()
        show()
        appears("Club not found")
        assertTrue(has(hasText("You may have left this club.")))
        assertFalse(has(hasText("Try again")))
    }

    @Test fun `when it can't be asked it says so, and can be tried again`() {
        service.before = { if (it.startsWith("club")) throw BackendError(500, "XX000", "no") }
        show()
        appears("Couldn't load this club.")
        service.before = {}
        button("Try again").performClick()
        appears("The Salt Road")
    }

    @Test fun `without a connection the last of it stays, and says how old it is`() {
        later { model.load() }
        until { model.page.value.club != null }
        service.before = { throw BackendError(null, "offline", "") }
        show()
        appears("These may be out of date. You're not connected.")
        assertTrue(has(hasText("The Salt Road")))
    }

    @Test fun `while your library is on its way neither button is there`() {
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it == "library") hold.await() }
        show()
        appears("You're at 41%")
        assertFalse(has(hasText("Log progress")) || has(hasText("Start reading")))
        hold.complete(Unit)
        appears("Log progress")
    }

    @Test @Config(qualifiers = "w560dp-h1000dp-xhdpi") fun `with room it all stands beside the cover`() {
        show()
        appears("The Salt Road")
        assertTrue(at("Log progress").left > at("The Salt Road").left)
        assertEquals("under the name, not under the cover", at("The Salt Road").left, at("You're at 41% · Ana Reyes leads at 71%").left, 2f)
    }

    private fun left(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().first().positionInRoot.x
    private fun high(what: SemanticsMatcher) = page.onAllNodes(what).fetchSemanticsNodes().first().positionInRoot.y

    @Config(qualifiers = "w800dp-h1000dp-xhdpi")
    @Test fun `on a wide screen each tab stands in two columns`() {
        service.withGoal().withQuests()
        show()
        appears("Log progress")
        assertTrue("in the middle, no wider than on the iPhone", left(isHeading() and hasText("Tidewater")) > with(page.density) { 40.dp.toPx() })
        val middle = with(page.density) { 400.dp.toPx() }
        assertTrue("the rows beside the book", left(hasText("Log progress")) < middle && left(hasText("Vote")) > middle && high(hasText("Vote")) < high(hasText("Log progress")))
        turnTo(ClubTab.Shelf)
        assertTrue("the shelf across both", high(hasText("Club library")) > high(hasText("Club card")))
        assertTrue("and under it the numbers beside what's in common", left(hasText("Club library")) < middle && left(hasText("Books in common")) > middle && high(hasText("Books in common")) < high(hasText("Club library")))
        turnTo(ClubTab.Members)
        assertTrue("the trophies beside its people", left(hasText("Leo Park")) < middle && left(hasText("Leaderboard")) > middle && left(hasText("Trophies")) > middle && high(hasText("Leaderboard")) < high(hasText("Trophies")))
        page.everyTargetIsBigEnough()
    }

    @Config(qualifiers = "w800dp-h1000dp-xhdpi", fontScale = 2f)
    @Test fun `and in one with large text`() {
        show()
        appears("Log progress")
        assertTrue(high(hasText("Vote")) > high(hasText("Log progress")))
        turnTo(ClubTab.Members)
        assertTrue(high(hasText("Leaderboard")) > high(hasText("Leo Park")))
    }

    @Config(fontScale = 2f)
    @Test fun `with large text everything is still there`() {
        show()
        appears("The Salt Road")
        for (words in listOf("Log progress", "Set a date")) assertTrue(words, has(hasText(words)))
        page.everyTargetIsBigEnough()
        turnTo(ClubTab.Members)
        for (words in listOf("Founder", "At 71%")) assertTrue(words, has(hasText(words)))
        page.everyTargetIsBigEnough()
    }
}

private const val AT_SEVEN = "Thu, Jan\u00A07, 7:00\u00A0PM\u00A0UTC"
