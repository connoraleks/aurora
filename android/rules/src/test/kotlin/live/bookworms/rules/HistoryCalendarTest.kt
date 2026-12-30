package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Test

class HistoryCalendarTest {
    @Test fun `a month lies on weeks that start on Monday`() = replay<String, List<List<String?>>>("history-grid", HistoryCalendar::weeks)

    @Serializable
    data class Moved(val month: String, val lastDay: String)

    @Test fun `turns months`() = replay<JsonArray, Moved>("history-months") { (from, months) ->
        val month = from.jsonPrimitive.content
        Moved(HistoryCalendar.add(month, months.jsonPrimitive.int), HistoryCalendar.lastDay(month))
    }

    @Serializable
    data class Opened(val month: String, val today: String, val days: List<String>, val asked: String? = null)

    @Test fun `a month opens on a day`() = replay<Opened, String>("history-day") { HistoryCalendar.dayToShow(it.month, it.today, it.days.lastOrNull(), it.asked) }

    @Test fun `titles a month and a day`() {
        assertEquals("2026-12", HistoryCalendar.month("2026-12-24"))
        assertEquals("December 2026", HistoryCalendar.monthTitle("2026-12"))
        assertEquals("Thursday, December 3", HistoryCalendar.dayTitle("2026-12-03", today = "2026-12-24"))
        assertEquals("Wednesday, December 3, 2025", HistoryCalendar.dayTitle("2025-12-03", today = "2026-12-24"))
    }
}
