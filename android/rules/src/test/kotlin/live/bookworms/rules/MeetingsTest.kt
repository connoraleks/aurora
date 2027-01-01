package live.bookworms.rules

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** What only the apps say about a club's meetings. */
class MeetingsTest {
    private val winter = "2027-01-08T00:30:00+00:00"
    private val summer = "2027-07-04T16:05:00+00:00"
    private fun plain(text: String?) = text?.replace('\u00A0', ' ')

    @Test fun `counts who comes`() {
        fun said(vararg answers: Coming) = Meetings.summary(answers.toList())
        assertEquals("No RSVPs yet", said())
        assertEquals("No RSVPs yet", said(Coming.No, Coming.No))
        assertEquals("1 going", said(Coming.Going, Coming.No))
        assertEquals("2 maybe", said(Coming.Maybe, Coming.Maybe))
        assertEquals("3 going · 1 maybe", said(Coming.Going, Coming.Maybe, Coming.Going, Coming.Going))
        assertEquals(listOf("Going", "Maybe", "Can't make it"), Coming.entries.map { it.label })
        assertEquals(listOf("going", "maybe", "not_going"), Coming.entries.map { it.key })
    }

    @Test fun `says the day where you are, and where the club is`() {
        assertEquals("Thu, Jan 7", MeetingTimes.day(winter, "America/New_York"))
        assertEquals("Fri, Jan 8", MeetingTimes.day(winter, "Europe/London"))
        assertEquals("Jan 7", MeetingTimes.short(winter, "America/New_York"))
        assertEquals("Jan 8", MeetingTimes.short(winter, "Nowhere/Land"))
        assertNull(MeetingTimes.day("infinity", "UTC"))
        assertNull(MeetingTimes.short("infinity", "UTC"))
    }

    @Test fun `says the club's time where that's another`() {
        assertEquals("Thu, Jan 7, 7:30 PM EST", plain(MeetingTimes.clubTime(winter, "America/New_York", "Europe/London")))
        assertNull(MeetingTimes.clubTime(winter, "America/New_York", "America/New_York"))
        // Phoenix keeps its clock in summer: the same as Denver in winter, an hour behind it in July.
        assertNull(MeetingTimes.clubTime(winter, "America/Phoenix", "America/Denver"))
        assertEquals("Sun, Jul 4, 9:05 AM MST", plain(MeetingTimes.clubTime(summer, "America/Phoenix", "America/Denver")))
        assertNull(MeetingTimes.clubTime(winter, "Nowhere/Land", "America/Denver"))
        assertNull(MeetingTimes.clubTime("infinity", "America/Phoenix", "America/Denver"))
    }

    @Test fun `says how far you'll be`() {
        fun by(perDay: Double?, percent: Double) = Estimates.byThen(FinishEstimate("", perDay), percent, "2027-01-04", "2027-01-11")
        assertEquals("you'll be about 53% in", by(1.5, 42.4))
        assertEquals("you'll have finished by then", by(1.5, 89.5))
        assertNull(by(null, 42.0))
    }

    @Test fun `names how long it takes`() {
        assertEquals(listOf("30 min", "1 hour", "1½ hours", "2 hours", "3 hours"), Meetings.LENGTHS.map(Meetings::length))
        assertEquals(listOf("15 min", "45 min", "1 h 45 min", "2½ hours", "24 hours"), listOf(15, 45, 105, 150, 1440).map(Meetings::length))
    }

    @Test fun `takes only links that are safe to open`() {
        for (good in listOf("", "https://meet.example/abc", "https://zoom.us/j/1?pwd=2")) assertNull(good, Meetings.videoProblem(good))
        for (bad in listOf("http://meet.example", "meet.example/abc", "https://", "https://meet example", "HTTPS://meet.example", "javascript:alert(1)", "https://a b\nc")) {
            assertEquals(bad, "Video links must start with https://", Meetings.videoProblem(bad))
        }
    }

    @Test fun `a day and a time on your clock are one moment`() {
        assertEquals("2027-01-07" to 19 * 60 + 30, MeetingTimes.onClock(Instant.parse("2027-01-08T00:30:00Z"), "America/New_York"))
        assertEquals("2027-01-08" to 30, MeetingTimes.onClock(Instant.parse("2027-01-08T00:30:59Z"), "Nowhere/Land"))
        assertEquals(Instant.parse("2027-01-08T00:30:00Z"), MeetingTimes.moment("2027-01-07", 19 * 60 + 30, "America/New_York"))
        assertEquals("in July an hour earlier on the world's clock", Instant.parse("2027-07-04T23:30:00Z"), MeetingTimes.moment("2027-07-04", 19 * 60 + 30, "America/New_York"))
        // At two that night the clocks went on to three.
        assertEquals("2027-03-14" to 3 * 60 + 30, MeetingTimes.onClock(MeetingTimes.moment("2027-03-14", 2 * 60 + 30, "America/New_York"), "America/New_York"))
        assertEquals(listOf("12:00 AM", "9:05 AM", "12:00 PM", "7:30 PM", "11:59 PM"), listOf(0, 9 * 60 + 5, 720, 19 * 60 + 30, 1439).map(MeetingTimes::clock))
    }

    @Test fun `says what's too long, in whole characters`() {
        assertNull(Meetings.tooLong("🐛".repeat(120), Meetings.LONGEST_TITLE))
        assertEquals("That's 121 characters. This can have 120.", Meetings.tooLong("🐛".repeat(121), Meetings.LONGEST_TITLE))
        assertEquals("That's 4,001 characters. This can have 4,000.", Meetings.tooLong("a".repeat(4001), Meetings.LONGEST_NOTES))
    }

    @Test fun `knows when it ends`() {
        assertEquals(Instant.parse("2027-01-08T02:00:00Z"), Meetings.end(winter, null))
        assertEquals(Instant.parse("2027-01-08T01:00:00Z"), Meetings.end(winter, "2027-01-08T01:00:00+00:00"))
        assertNull(Meetings.end("infinity", null))
        assertEquals(45, Meetings.minutes(winter, "2027-01-08T01:15:00+00:00"))
        assertEquals(90, Meetings.minutes(winter, null))
    }
}
