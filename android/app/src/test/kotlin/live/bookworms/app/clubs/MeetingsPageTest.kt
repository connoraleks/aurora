package live.bookworms.app.clubs

import android.content.Intent
import android.provider.CalendarContract.EXTRA_EVENT_BEGIN_TIME
import android.provider.CalendarContract.EXTRA_EVENT_END_TIME
import android.provider.CalendarContract.Events
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.isHeading
import java.time.Instant
import java.util.TimeZone
import kotlinx.coroutines.CompletableDeferred
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ME
import live.bookworms.app.data.Rsvp
import live.bookworms.app.design.everyTargetIsBigEnough
import live.bookworms.rules.ClubRole
import live.bookworms.rules.Coming
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** When a club meets, all of it and each time by itself. */
class MeetingsPageTest : OnMeetings() {
    private fun heading(words: String) = has(isHeading() and hasText(words))
    private fun pills(label: String) = page.onAllNodes(hasText(label) and hasClickAction())
    private fun stands(label: String, at: Int = 0) = pills(label).fetchSemanticsNodes()[at].config[SemanticsProperties.StateDescription]
    private fun options(choice: String) {
        called("Meeting options").press()
        pick(choice)
    }

    // All of them

    @Test fun `what's coming is first, and what's over after it`() {
        all()
        appears("First meeting")
        for (words in listOf("Meetings", "Upcoming", "Past")) assertTrue(words, heading(words))
        val rows = listOf("Chapters 1 to 9", "Book club", "Emma, all of it", "First meeting").map { row(it).fetchSemanticsNode().positionInRoot.y }
        assertEquals(rows.sorted(), rows)
        assertTrue(has(hasText(day("Thu, Jan 7, 7:00 PM UTC") + " · The Anchor, back room") and hasText("1 going · 1 maybe")))
        assertTrue("no place, and nobody said anything", has(hasText(day("Thu, Feb 4, 7:00 PM UTC")) and hasText("No RSVPs yet")))
        row("Chapters 1 to 9").press()
        row("First meeting").press()
        assertEquals(listOf("meeting m-1 of tide", "meeting m-older of tide"), opened)
        assertEquals("you answer only what's coming", 2, pills("Going").fetchSemanticsNodes().size)
        page.everyTargetIsBigEnough()
    }

    @Test fun `you say whether you come, and take it back`() {
        all()
        appears("Book club")
        assertEquals("Off" to "Off", stands("Going") to stands("Maybe"))
        pills("Going")[0].press()
        until { stands("Going") == "On" }
        assertEquals("of the other you said nothing", "Off", stands("Going", 1))
        appears("2 going · 1 maybe")
        until { yours() == Coming.Going }
        pills("Can't make it")[0].press()
        until { yours() == Coming.No }
        assertEquals("Off" to "On", stands("Going") to stands("Can't make it"))
        appears("1 going · 1 maybe")
        pills("Can't make it")[0].press()
        until { yours() == null }
        assertEquals("Off", stands("Can't make it"))
    }

    @Test fun `an answer that isn't saved goes back`() {
        all()
        appears("Book club")
        fails("answerMeeting", broken)
        pills("Maybe")[0].press()
        until { notes.now.value?.text == "Couldn't save your answer. Try again." }
        until { stands("Maybe") == "Off" }
        appears("1 going · 1 maybe")
    }

    @Test fun `with nothing planned the admin is told what to do, and a member who does it`() {
        service.meetings = emptyList()
        all()
        appears("Nothing scheduled")
        assertTrue(has(hasText("Schedule the next meeting and members can RSVP.")))
        assertFalse(has(hasText("Past")))
        role(ClubRole.Member)
        later { model.load() }
        appears("An admin will schedule the next one.")
        assertFalse(has(hasText("Schedule the next meeting and members can RSVP.")))
    }

    @Test fun `what couldn't be asked is said, and asked again`() {
        fails("comingMeetings", broken)
        all()
        appears("Couldn't load meetings.")
        assertTrue("what's over is known", has(hasText("First meeting")))
        assertFalse("nobody knows that", has(hasText("Nothing scheduled")))
        service.before = {}
        button("Try again").press()
        appears("Chapters 1 to 9")
        goes("Couldn't load meetings.")
        fails("", lost)
        later { model.load() }
        appears("These may be out of date. You're not connected.")
        assertTrue(has(hasText("Chapters 1 to 9")) && has(hasText("First meeting")))
    }

    @Test fun `what's over can fail by itself`() {
        fails("pastMeetings", lost)
        all()
        appears("You're not connected. Connect to see past meetings.")
        assertTrue(has(hasText("Chapters 1 to 9")))
        service.before = {}
        button("Try again").press()
        appears("First meeting")
        goes("Connect to see past meetings.")
    }

    @Test fun `when neither can be asked there's one way to try again`() {
        service.before = { if ("Meetings " in it) throw lost }
        all()
        appears("Connect to see meetings.")
        assertFalse(has(says("past meetings")))
    }

    @Test fun `you were taken out of the club`() {
        all()
        appears("Book club")
        service.clubs = service.clubs.filter { it.id != "tide" }
        later { model.load() }
        appears("Club not found")
        assertFalse(has(hasText("Book club")) || has(hasText("First meeting")))
    }

    @Test @Config(qualifiers = "w320dp-h640dp-xhdpi", fontScale = 2f) fun `it fits a small phone with large text`() {
        all()
        appears("Book club")
        page.everyTargetIsBigEnough()
        val pills = listOf("Going", "Maybe", "Can't make it").map { pills(it)[0].fetchSemanticsNode() }
        with(page.density) { for (one in pills) assertTrue("${one.positionInRoot}", one.positionInRoot.x + one.size.width <= 320.dpToPx()) }
    }

    private fun Int.dpToPx() = this * page.density.density

    // One of them

    @Test fun `one says all there is to know`() {
        one()
        appears("Bring cake, and your favorite line.")
        assertTrue(heading("Chapters 1 to 9"))
        assertTrue("when it is for you", has(hasText(day("Thu, Jan 7, 7:00 PM UTC"))))
        assertTrue("and for the club", has(hasText("Club time: " + day("Thu, Jan 7, 2:00 PM EST"))))
        assertTrue(has(hasText("The Anchor, back room")))
        assertTrue(heading("Who's coming") && heading("Going") && heading("Maybe"))
        assertFalse("nobody said that", heading("Can't make it"))
        assertTrue(has(hasText("1 going · 1 maybe")))
        for (open in listOf("TIDEWATER", "Discussing The Salt Road", "Discussion", "Ana Reyes", "Leo Park")) row(open).press()
        assertEquals(listOf("club tide", "book salt", "talk of tide about cb-salt", "person ana_reads", "person leo_reads"), opened)
        row("Join the video call").press()
        assertEquals("https://meet.example/abc", shadowOf(page.activity).nextStartedActivity.dataString)
        page.everyTargetIsBigEnough()
    }

    @Test fun `on the club's own clock it's said once`() {
        val here = TimeZone.getDefault()
        TimeZone.setDefault(TimeZone.getTimeZone("America/Toronto"))
        try {
            one()
            appears(day("Thu, Jan 7, 2:00 PM EST"))
            assertFalse(has(says("Club time")))
        } finally {
            TimeZone.setDefault(here)
        }
    }

    @Test fun `one with nothing but a time says no more than that`() {
        one("m-2")
        appears("Who's coming")
        for (words in listOf("Join the video call", "Discuss", "null")) assertFalse(words, has(says(words)))
        assertTrue(has(hasText("No RSVPs yet")))
    }

    @Test fun `a link that isn't a safe one leads nowhere`() {
        meeting { it.copy(video = "http://meet.example/abc") }
        one()
        appears("The Anchor, back room")
        assertFalse(has(says("video call")))
    }

    @Test fun `who left, and who you can't see, is among them without a page`() {
        meeting { it.copy(rsvps = it.rsvps + Rsvp("x", Coming.No, null)) }
        one()
        appears("Who's coming")
        assertTrue(has(hasText("Member")) && heading("Can't make it"))
        assertFalse(has(hasText("Member") and hasClickAction()))
        assertTrue("who can't come isn't counted", has(hasText("1 going · 1 maybe")))
    }

    @Test fun `your answer is on both pages`() {
        one()
        appears("Who's coming")
        pills("Maybe")[0].press()
        until { stands("Maybe") == "On" }
        appears("1 going · 2 maybe")
        assertTrue(has(hasText("Sam Rivers")))
        assertEquals(Coming.Maybe, model.page.value.coming!!.first().answerOf(ME))
    }

    @Test fun `it goes into the calendar filled in`() {
        one()
        appears("Who's coming")
        button("Add to calendar").press()
        val asked = shadowOf(page.activity).nextStartedActivity
        assertEquals(Intent.ACTION_INSERT to Events.CONTENT_URI, asked.action to asked.data)
        assertEquals("Chapters 1 to 9 · Tidewater", asked.getStringExtra(Events.TITLE))
        assertEquals("2027-01-07T19:00:00Z" to "2027-01-07T20:30:00Z", asked.time(EXTRA_EVENT_BEGIN_TIME) to asked.time(EXTRA_EVENT_END_TIME))
        assertEquals("The Anchor, back room", asked.getStringExtra(Events.EVENT_LOCATION))
        assertEquals("Bring cake, and your favorite line.\n\nhttps://meet.example/abc", asked.getStringExtra(Events.DESCRIPTION))
    }

    private fun Intent.time(name: String) = "${Instant.ofEpochMilli(getLongExtra(name, 0))}"

    @Test fun `one without an end takes an hour and a half there`() {
        one("m-2")
        appears("Who's coming")
        options("Add to calendar")
        val asked = shadowOf(page.activity).nextStartedActivity
        assertEquals("2027-02-04T20:30:00Z", asked.time(EXTRA_EVENT_END_TIME))
        assertNull(asked.getStringExtra(Events.EVENT_LOCATION))
        assertNull(asked.getStringExtra(Events.DESCRIPTION))
    }

    @Test fun `a phone without a calendar, or a browser, says so`() {
        shadowOf(RuntimeEnvironment.getApplication()).checkActivities(true)
        one()
        appears("Who's coming")
        button("Add to calendar").press()
        appears("There's no calendar app here to add it to.")
        dialog("OK").press()
        row("Join the video call").press()
        appears("There's no browser here to open it with.")
    }

    @Test fun `who runs the club deletes one, once asked`() {
        one()
        appears("Who's coming")
        called("Meeting options").press()
        assertFalse("there's nobody to report it to but you", has(hasText("Report")))
        pick("Delete meeting")
        appears("Members' RSVPs go with it.")
        val hold = CompletableDeferred<Unit>()
        service.before = { if (it.startsWith("myClubs") || it.startsWith("club ")) hold.await() }
        dialog("Delete").press()
        until { asked("callOffMeeting").isNotEmpty() }
        page.waitForIdle()
        assertFalse("it doesn't say it's lost before the page is gone", has(says("Meeting not found")))
        hold.complete(Unit)
        until { opened == listOf("back") }
        assertEquals(listOf("callOffMeeting tide m-1"), asked("callOffMeeting"))
    }

    @Test fun `one that couldn't be deleted is still there`() {
        one()
        appears("Who's coming")
        fails("callOffMeeting", broken)
        options("Delete meeting")
        dialog("Delete").press()
        appears("Couldn't delete the meeting.")
        dialog("OK").press()
        assertTrue(has(hasText("Who's coming")) && opened.isEmpty())
    }

    @Test fun `a member reports one`() {
        role(ClubRole.Member)
        one()
        appears("Who's coming")
        called("Meeting options").press()
        assertFalse(has(hasText("Delete meeting")))
        pick("Report")
        appears("Report meeting")
        page.onNode(hasText("Spam") and hasAnyAncestor(isDialog())).press()
        page.onNode(hasText("Send report") and hasAnyAncestor(isDialog())).press()
        until { asked("reportMeeting") == listOf("reportMeeting m-1 spam null") }
    }

    @Test fun `one that was called off isn't found`() {
        one()
        appears("Who's coming")
        service.meetings = service.meetings.filter { it.id != "m-1" }
        later { model.load() }
        appears("Meeting not found")
        assertTrue(has(hasText("It may have been canceled.")))
        assertFalse(has(says("Meeting options")))
    }

    @Test fun `one that can't be asked for says why, and is asked for again`() {
        fails("meeting ", lost)
        one("m-old")
        appears("You're not connected. Connect to see this meeting.")
        service.before = {}
        button("Try again").press()
        appears("Emma, all of it")
        fails("club ", BackendError(500, "XX000", "no"))
        later { model.open("m-old") }
        appears("These may be out of date. Couldn't load this meeting.")
    }

    @Test fun `one that's known from before says when it may have changed`() {
        fails("meeting ", lost)
        later { model.load() }
        one("m-old")
        appears("These may be out of date. You're not connected.")
        assertTrue(has(hasText("Emma, all of it")))
    }

    @Test @Config(fontScale = 2f) fun `large text has room for all of it`() {
        meeting { it.copy(title = "Everything we didn't get to say about the first nine chapters", notes = "Bring cake. ".repeat(40)) }
        one()
        appears("Who's coming")
        page.everyTargetIsBigEnough()
    }
}
