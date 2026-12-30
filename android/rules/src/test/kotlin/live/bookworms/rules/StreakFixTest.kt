package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class StreakFixTest {
    @Test fun `says what a fix does and how many are left`() = replay<Int, String>("fix-note", StreakFix::note)

    @Test fun `says why a day can't be fixed`() = replay<String, String>("fix-error", StreakFix::error)

    @Serializable
    data class Said(val short: String, val long: String, val says: String)

    @Test fun `names a day and what a tap does`() = replay<FixDay, Said>("fix-day") { Said(StreakFix.short(it.date), StreakFix.long(it.date), StreakFix.says(it)) }

    @Serializable
    data class Asked(val days: List<FixDay>, val hasActivity: Boolean)

    @Test fun `shows only with a day to fix or to take back`() = replay<Asked, Boolean>("fix-shows") { StreakFix.shows(FixWeek(it.days, 1), it.hasActivity) }
}
