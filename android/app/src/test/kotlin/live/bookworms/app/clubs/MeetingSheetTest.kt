package live.bookworms.app.clubs

import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.onLast
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.test.espresso.Espresso
import java.time.Instant
import java.time.ZoneId
import java.util.TimeZone
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.launch
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.Meeting
import live.bookworms.app.data.MeetingPlan
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.annotation.Config

/** An admin says when a club meets, and says it anew. */
class MeetingSheetTest : OnMeetings() {
    private val usual = MeetingPlan("Book club", Instant.parse("2027-01-07T19:00:00Z"), Instant.parse("2027-01-07T20:30:00Z"), ZoneId.systemDefault().id, clubBookId = "cb-salt")

    private fun schedule() {
        all()
        appears("Book club")
        called("Schedule a meeting").press()
        appears("Starts")
    }

    private fun edit(id: String = "m-1") {
        one(id)
        appears("Who's coming")
        called("Meeting options").press()
        pick("Edit")
        appears("Starts")
    }

    private fun box(name: String) = page.onNode(hasSetTextAction() and hasText(name))
    private fun write(name: String, words: String) = box(name).performTextReplacement(words)
    private fun field(name: String) = page.onNode(hasContentDescription("$name: ", substring = true))
    private fun SemanticsNodeInteraction.says() = fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.ContentDescription].single()
    private fun save() = button("Save")
    private fun gone() = until { page.onAllNodes(isDialog()).fetchSemanticsNodes().isEmpty() }
    private fun choose(list: String, choice: String) {
        field(list).press()
        appears(choice)
        page.onAllNodes(hasText(choice) and hasClickAction()).onLast().performSemanticsAction(SemanticsActions.OnClick)
        page.waitForIdle()
    }

    /** The one that came or changed, as it was asked for. */
    private fun planned(id: String): Meeting = service.meetings.first { it.id == id }
    private val where = "Where (optional)"
    private val link = "Video link, https://… (optional)"
    private val notes_ = "Chapters to cover, what to bring…"

    // A new one

    @Test fun `it starts with next week at seven, about the book you're reading`() {
        schedule()
        assertEquals("Day: Thu, Jan 7, 2027", field("Day").says())
        assertEquals("Time: 7:00 PM", field("Time").says())
        assertEquals("Length: 1½ hours", field("Length").says())
        assertEquals("Book: The Salt Road", field("Book").says())
        page.everyTargetIsBigEnough()
        save().press()
        gone()
        assertTrue("${service.meetings}", planned("planned-5").isAs(usual))
        until { page.onAllNodes(hasText("Book club") and hasClickAction()).fetchSemanticsNodes().size == 2 }
    }

    @Test fun `all of it is as you say`() {
        schedule()
        write("Title", "  The end  ")
        field("Day").press()
        page.waitForIdle()
        page.onNode(hasClickAction() and hasText("January 20, 2027", substring = true)).performClick()
        button("Set").performClick()
        field("Time").press()
        appears("AM")
        page.onNode(hasText("AM") and hasClickAction()).performClick()
        button("Set").performClick()
        choose("Length", "2 hours")
        choose("Book", "None")
        write(where, " My place ")
        write(link, " https://meet.example/abc ")
        write(notes_, "Bring cake.\n")
        assertEquals(listOf("Day: Wed, Jan 20, 2027", "Time: 7:00 AM", "Length: 2 hours", "Book: None"), listOf("Day", "Time", "Length", "Book").map { field(it).says() })
        save().press()
        gone()
        val plan = MeetingPlan("The end", Instant.parse("2027-01-20T07:00:00Z"), Instant.parse("2027-01-20T09:00:00Z"), ZoneId.systemDefault().id, "My place", "https://meet.example/abc", "Bring cake.")
        assertTrue("${service.meetings}", planned("planned-5").isAs(plan))
    }

    @Test fun `the time you didn't set stays as it was`() {
        schedule()
        field("Time").press()
        appears("AM")
        page.onNode(hasText("AM") and hasClickAction()).performClick()
        page.onAllNodes(hasText("Cancel") and hasClickAction()).onLast().performClick()
        assertEquals("Time: 7:00 PM", field("Time").says())
    }

    @Test fun `it's on the phone's own clock`() = elsewhere("America/New_York") {
        schedule()
        save().press()
        gone()
        assertTrue("${service.meetings}", planned("planned-5").isAs(usual.copy(at = Instant.parse("2027-01-08T00:00:00Z"), ends = Instant.parse("2027-01-08T01:30:00Z"), zone = "America/New_York")))
    }

    @Test fun `only who looks after the club says when it meets`() {
        role(ClubRole.Member)
        all()
        appears("First meeting")
        assertFalse(has(hasContentDescription("Schedule a meeting")))
    }

    // What can't be

    @Test fun `it needs a title, and nothing may be too long`() {
        schedule()
        write("Title", "  ")
        save().assertIsNotEnabled()
        write("Title", "a".repeat(121))
        appears("That's 121 characters. This can have 120.")
        save().assertIsNotEnabled()
        write("Title", "a".repeat(120))
        save().assertIsEnabled()
        for ((name, most) in listOf(where to "300", link to "500", notes_ to "4,000")) {
            val one = most.replace(",", "").toInt() + 1
            write(name, if (name == link) "https://" + "a".repeat(one - 8) else "a".repeat(one))
            appears("That's ${"%,d".format(one)} characters. This can have $most.")
            save().assertIsNotEnabled()
            write(name, "")
            save().assertIsEnabled()
        }
    }

    @Test fun `a link that isn't one is said, and nothing goes up`() {
        schedule()
        write(link, "meet.example/abc")
        assertFalse("not while you write", has(says("Video links must start with https://")))
        save().press()
        appears("Video links must start with https://")
        assertEquals(emptyList<String>(), asked("scheduleMeeting"))
        write(link, "https://meet.example/abc")
        until { !has(says("Video links must start with https://")) }
        save().press()
        gone()
        assertEquals("https://meet.example/abc", planned("planned-5").video)
    }

    @Test fun `a time that has passed is said, but it's yours to say`() {
        schedule()
        assertFalse(has(says("That time has passed.")))
        time = Instant.parse("2027-01-07T19:30:00Z")
        choose("Length", "3 hours")
        appears("That time has passed.")
        save().assertIsEnabled()
    }

    @Test fun `one that wasn't saved stays, and goes up when it's tried again`() {
        schedule()
        write("Title", "The end")
        fails("scheduleMeeting", broken)
        save().press()
        appears("Couldn't save the meeting. Try again.")
        assertEquals("nothing is there yet", 4, service.meetings.size)
        service.before = {}
        save().press()
        gone()
        assertEquals("The end", planned("planned-5").title)
    }

    @Test fun `a lost answer and a change after it make one meeting`() {
        schedule()
        service.after = { if (it.startsWith("scheduleMeeting")) { service.before = { throw lost }; throw BackendError(504, "timeout", "") } }
        save().press()
        appears("Couldn't save the meeting. Try again.")
        service.before = {}
        service.after = {}
        write("Title", "The end")
        save().press()
        gone()
        assertEquals(5, service.meetings.size)
        assertEquals("The end", planned("planned-5").title)
    }

    @Test fun `a book that's taken off the club meanwhile is none`() {
        schedule()
        service.clubPages += "tide" to service.clubPages.getValue("tide").copy(books = emptyList())
        page.runOnUiThread { MainScope().launch { club.load() } }
        until { !has(hasContentDescription("Book: ", substring = true)) }
        save().press()
        gone()
        assertTrue("${service.meetings}", planned("planned-5").isAs(usual.copy(clubBookId = null)))
    }

    @Test fun `tapped twice it's planned once`() {
        schedule()
        val held = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("scheduleMeeting")) held.await() }
        val tap = save().fetchSemanticsNode().config[SemanticsActions.OnClick].action!!
        page.runOnUiThread { tap(); tap() }
        page.waitForIdle()
        held.complete(Unit)
        gone()
        assertEquals(1, asked("scheduleMeeting").size)
    }

    // Leaving

    @Test fun `it goes at once when nothing was said, and asks when something was`() {
        schedule()
        called("Cancel").press()
        gone()
        called("Schedule a meeting").press()
        appears("Starts")
        choose("Length", "30 min")
        page.runOnUiThread { Espresso.pressBackUnconditionally() }
        appears("Discard what you wrote?")
        button("Keep writing").press()
        assertEquals("Length: 30 min", field("Length").says())
        called("Cancel").press()
        appears("Discard what you wrote?")
        button("Discard").press()
        gone()
        called("Schedule a meeting").press()
        appears("Starts")
        assertEquals("the next one starts anew", "Length: 1½ hours", field("Length").says())
    }

    @Test fun `what you said is still there when the phone is turned`() {
        schedule()
        write("Title", "The end")
        write(where, "My place")
        choose("Length", "3 hours")
        choose("Book", "None")
        turn.emulateSavedInstanceStateRestore()
        appears("Starts")
        assertTrue(has(hasSetTextAction() and hasText("The end")) && has(hasSetTextAction() and hasText("My place")))
        assertEquals("Length: 3 hours" to "Book: None", field("Length").says() to field("Book").says())
        called("Cancel").press()
        appears("Discard what you wrote?")
    }

    // One that's there

    @Test fun `what you don't touch stays as it is`() {
        meeting { it.copy(at = "2027-01-07T19:00:30+00:00", ends = "2027-01-07T19:45:30+00:00") }
        val before = planned("m-1")
        elsewhere("Europe/Berlin") {
            edit()
            assertEquals(listOf("Day: Thu, Jan 7, 2027", "Time: 8:00 PM", "Length: 45 min"), listOf("Day", "Time", "Length").map { field(it).says() })
            appears("Club time: " + day("Thu, Jan 7, 2:00 PM EST"))
            save().assertIsEnabled()
            write(where, "")
            save().press()
            gone()
        }
        assertEquals(before.copy(place = null), planned("m-1").copy(at = before.at, ends = before.ends))
        assertEquals(Instant.parse("2027-01-07T19:00:30Z"), live.bookworms.rules.MeetingTimes.moment(planned("m-1").at))
        assertEquals(Instant.parse("2027-01-07T19:45:30Z"), live.bookworms.rules.MeetingTimes.moment(planned("m-1").ends!!))
    }

    @Test fun `another time is on your clock, in the club's zone`() = elsewhere("Europe/Berlin") {
        edit()
        field("Time").press()
        appears("AM")
        page.onNode(hasText("AM") and hasClickAction()).performClick()
        button("Set").performClick()
        appears("Club time: " + day("Thu, Jan 7, 2:00 AM EST"))
        save().press()
        gone()
        assertEquals("America/New_York" to Instant.parse("2027-01-07T07:00:00Z"), planned("m-1").zone to live.bookworms.rules.MeetingTimes.moment(planned("m-1").at))
    }

    @Test fun `a book the club has finished stays with its meeting`() {
        edit("m-old")
        assertEquals("Book: Emma", field("Book").says())
        choose("Book", "The Salt Road")
        choose("Book", "Emma")
        assertFalse("it was when it was", has(says("That time has passed.")))
        write(where, "My place")
        save().press()
        gone()
        assertEquals("cb-Emma" to "My place", planned("m-old").let { it.clubBookId to it.place })
    }

    @Test fun `one that was called off meanwhile is said, and what you wrote stays`() {
        edit()
        write("Title", "The end")
        service.meetings = service.meetings.filter { it.id != "m-1" }
        save().press()
        appears("That meeting was called off.")
        assertTrue(has(hasSetTextAction() and hasText("The end")))
    }

    @Test fun `a member can't change one`() {
        role(ClubRole.Member)
        one()
        appears("Who's coming")
        called("Meeting options").press()
        appears("Report")
        assertFalse(has(hasText("Edit")))
    }

    @Test @Config(fontScale = 2f) fun `large text has room`() {
        schedule()
        page.everyTargetIsBigEnough()
        field("Time").press()
        appears("Set")
    }

    private fun elsewhere(zone: String, work: () -> Unit) {
        val here = TimeZone.getDefault()
        try {
            TimeZone.setDefault(TimeZone.getTimeZone(zone))
            work()
        } finally {
            TimeZone.setDefault(here)
        }
    }
}
