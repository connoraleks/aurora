package live.bookworms.rules

import kotlinx.serialization.Serializable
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
}
