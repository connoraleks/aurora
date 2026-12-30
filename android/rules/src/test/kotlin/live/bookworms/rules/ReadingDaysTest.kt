package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class ReadingDaysTest {
    @Serializable
    data class Counted(val effort: Double, val read: Boolean, val short: String)

    @Test fun `what a day counts for, and what its bar says`() = replay<DayActivity, Counted>("stats-day") { Counted(it.effort, it.wasRead, it.short) }

    @Serializable
    data class Amount(val amount: String, val hours: String)

    @Test fun `what days add up to`() = replay<List<Int>, Amount>("stats-amount") { (pages, seconds) -> Amount(ReadingDays.amount(pages, seconds), ReadingDays.hours(seconds)) }

    private fun day(date: String, pages: Int = 0, percent: Double = 0.0, minutes: Int? = null) = DayActivity(date, pages, percent = percent, minutes = minutes)

    @Test fun `a streak says how long it is and whether today is still open`() {
        assertEquals("5-day streak. Nice.", ReadingDays.streak(5, atRisk = false, emptyList()))
        assertEquals("5-day streak. Read today to keep it going.", ReadingDays.streak(5, atRisk = true, emptyList()))
    }

    @Test fun `without a streak it says when you last read`() {
        assertEquals("Log some reading today to start a streak.", ReadingDays.streak(0, atRisk = false, emptyList()))
        assertEquals("Log some reading today to start a streak.", ReadingDays.streak(0, atRisk = false, listOf(day("2026-12-23"))))
        val week = listOf(day("2026-12-20", pages = 4), day("2026-12-21", percent = 2.0), day("2026-12-22"), day("2026-12-23"))
        assertEquals("Last read Monday. Read today to start a new streak.", ReadingDays.streak(0, atRisk = false, week))
        // A timed sitting is reading too.
        assertEquals("Last read Tuesday. Read today to start a new streak.", ReadingDays.streak(0, atRisk = false, week.dropLast(1).dropLast(1) + day("2026-12-22", minutes = 20)))
    }

    @Test fun `the year of squares says how many days had reading`() {
        assertEquals("0 days with reading", ReadingDays.daysRead(0))
        assertEquals("1 day with reading", ReadingDays.daysRead(1))
        assertEquals("212 days with reading", ReadingDays.daysRead(212))
    }

    @Test fun `the year's bars name the months with a finished book`() {
        assertEquals("None yet this year", ReadingDays.months(List(12) { 0 }, through = 11))
        assertEquals("January 2, March 1", ReadingDays.months(listOf(2, 0, 1) + List(9) { 0 }, through = 11))
        assertEquals("January 2", ReadingDays.months(listOf(2, 0, 1) + List(9) { 0 }, through = 1))
    }
}
