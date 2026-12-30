package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class PaceGoalsTest {
    @Serializable
    private data class Start(val usual: PaceUnit, val average: DailyAverage)

    @Serializable
    private data class Suggested(val unit: PaceUnit, val target: Int)

    @Serializable
    private data class Going(val goal: PaceGoal, val now: Int)

    private val today = "2026-12-29"

    @Test
    fun `a new one counts what you log, a fifth above what you read now`() = replay<Start, Suggested>("pace-start") {
        val unit = PaceGoals.startingUnit(it.usual, it.average)
        Suggested(unit, PaceGoals.suggestTarget(it.average.of(unit), unit))
    }

    @Test
    fun `it ends with the month, or the next one when that's close`() = replay<String, String>("pace-end") { PaceGoals.suggestEnd(it) }

    @Test
    fun `how it's going`() = replay<Going, PaceProgress>("pace-progress") { PaceGoals.progress(it.goal, it.now, today) }

    @Test
    fun `what a week is called`() = replay<String, String>("pace-week") { PaceGoals.weekLabel(it, today) }
}
