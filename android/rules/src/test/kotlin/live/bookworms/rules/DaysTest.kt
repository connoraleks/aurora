package live.bookworms.rules

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Test

class DaysTest {
    @Serializable
    data class Question(val ask: String, val instant: String = "", val zone: String = "", val day: String = "", val days: Int = 0, val to: String = "")

    @Test
    fun `counts days as the website does`() = replay<Question, String>("days") {
        when (it.ask) {
            "dayKey" -> Days.dayKey(it.instant, it.zone)
            "addDays" -> Days.addDays(it.day, it.days)
            "daysBetween" -> Days.daysBetween(it.day, it.to).toString()
            "weekday" -> Days.weekday(it.day).toString()
            "shortDay" -> Days.shortDay(it.day)
            else -> error("${it.ask} isn't asked here")
        }
    }

    @Test
    fun `a day with its time is told in the phone's own zone`() = assertEquals("Dec 31 at 7:05 PM", Days.dayTime(Instant.parse("2027-01-01T00:05:00Z"), ZoneId.of("America/New_York")))
}
