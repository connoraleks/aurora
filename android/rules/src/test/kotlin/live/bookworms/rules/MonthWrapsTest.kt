package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Assert.assertEquals
import org.junit.Test

class MonthWrapsTest {
    @Serializable
    data class Opened(val months: List<String>, val today: String)

    @Test fun `it opens on the month just ended for a week`() = replay<Opened, String?>("wrap-first-month") { MonthWraps.first(it.months, it.today) }

    @Serializable
    data class Picks(val most: Int, val picks: List<String>)

    @Test fun `a picture starts with the first few a month has`() = replay<List<String>, Picks>("wrap-picks") { Picks(MonthWraps.MOST, MonthWraps.picks(it)) }

    @Serializable
    data class Ticked(val picked: List<String>, val stat: String)

    @Serializable
    data class Now(val can: Boolean, val picked: List<String>)

    @Test fun `a number goes on or off, never past what fits and never to none`() =
        replay<Ticked, Now>("wrap-toggle") { Now(MonthWraps.canToggle(it.picked, it.stat), MonthWraps.toggle(it.picked, it.stat)) }

    @Test fun `a number from a newer website is left out`() {
        val month = WrapMonth("2026-11", "November 2026", listOf(WrapLine("books", "4 books finished"), WrapLine("naps", "9 naps")), hasCovers = true)
        assertEquals(listOf("books"), MonthWraps.known(listOf(month)).single().stats.map { it.stat })
    }
}
