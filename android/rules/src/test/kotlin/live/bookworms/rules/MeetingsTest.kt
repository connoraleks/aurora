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

    @Test fun `knows when it ends`() {
        assertEquals(Instant.parse("2027-01-08T02:00:00Z"), Meetings.end(winter, null))
        assertEquals(Instant.parse("2027-01-08T01:00:00Z"), Meetings.end(winter, "2027-01-08T01:00:00+00:00"))
        assertNull(Meetings.end("infinity", null))
        assertEquals(45, Meetings.minutes(winter, "2027-01-08T01:15:00+00:00"))
        assertEquals(90, Meetings.minutes(winter, null))
    }
}
