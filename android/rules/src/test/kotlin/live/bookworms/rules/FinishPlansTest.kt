package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class FinishPlansTest {
    @Serializable
    private data class Asked(val copy: PlanCopy, val finishBy: String, val average: DailyAverage? = null)

    @Serializable
    private data class Plan(val perDay: String, val fits: Boolean? = null, val note: String? = null)

    @Serializable
    private data class Said(val plan: Plan? = null, val line: String)

    @Serializable
    private data class Label(val finishBy: String, val club: FinishGoal.Club? = null)

    private val today = "2026-12-29"

    @Test
    fun `what finishing by a day takes, and whether it fits how much you read`() = replay<Asked, Said>("finish-plan") {
        val plan = FinishPlans.of(it.copy, it.finishBy, today, it.average)
        Said(plan?.run { Plan(perDay, fits, note) }, FinishPlans.line(plan, it.finishBy, today))
    }

    @Test
    fun `the day it's for, yours or a club's`() = replay<Label, String>("finish-label") { FinishPlans.label(it.finishBy, it.club, today) }

    @Test
    fun `a year out is the latest`() = replay<String, String>("finish-latest") { FinishPlans.latest(it) }
}
