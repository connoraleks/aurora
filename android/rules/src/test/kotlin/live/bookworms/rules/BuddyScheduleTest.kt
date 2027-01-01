package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** A book split over the weeks two dates make, as the website splits it. */
class BuddyScheduleTest {
    @Serializable
    private data class Span(val starts: String, val ends: String)

    @Test fun `how many weeks two days make`() = replay<Span, Int>("buddy-weeks") { BuddySchedule.count(it.starts, it.ends) }

    @Serializable
    private data class Range(val first: String, val last: String)

    @Test fun `what a week covers`() = replay<Range, String>("buddy-ranges") { BuddySchedule.range(it.first, it.last) }

    @Serializable
    private data class Split(val starts: String, val ends: String, val chapters: List<ScheduleChapter>, val pages: Int?)

    @Test fun `split into weeks`() = replay<Split, List<BuddyWeek>>("buddy-splits") { BuddySchedule.split(it.starts, it.ends, it.chapters, it.pages) }

    @Test fun `the week that's on`() {
        val weeks = BuddySchedule.split("2027-01-05", "2027-01-18")
        replay<String, Int?>("buddy-this-week") { BuddySchedule.now(weeks, it) }
    }

    @Serializable
    private data class Dates(val starts: String?, val ends: String?)

    @Test fun `its days in a line`() = replay<Dates, String?>("buddy-dates") { BuddySchedule.dates(it.starts, it.ends) }

    @Serializable
    private data class Against(val week: BuddyWeek, val mine: Double?, val today: String)

    @Test fun `where you stand against a week`() = replay<Against, String>("buddy-week-standings") { BuddySchedule.standing(it.week, it.mine, it.today).name.lowercase() }

    @Test fun `a title with a picture in it isn't cut through the middle of that`() {
        val long = BuddySchedule.range("📚".repeat(90), "📚".repeat(90))
        assertEquals("📚".repeat(79) + "…", long)
        assertTrue(Words.length(long) <= BuddySchedule.LONGEST_LABEL)
    }
}
