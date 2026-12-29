package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class PercentTest {
    @Serializable
    data class Answer(val whole: Int, val text: String, val reach: Int, val amount: Int)

    @Test
    fun `rounds as the website does`() = replay<Double, Answer>("percent") {
        Answer(Percent.whole(it), Percent.text(it), Percent.reach(it), Percent.amount(it))
    }

    @Test
    fun `a number that isn't one is nothing`() = assertEquals(0, Percent.whole(Double.NaN))
}
