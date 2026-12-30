package live.bookworms.rules

import kotlinx.serialization.Serializable
import org.junit.Test

class ShelfGoalsTest {
    @Serializable
    private data class Shelf(val finished: Int, val total: Int, val finishBy: String? = null)

    @Serializable
    private data class Said(val line: String, val pace: String? = null)

    private val today = "2026-12-29"

    @Test
    fun `how far a shelf is, and how often to finish one`() = replay<Shelf, Said>("shelf-goal") {
        val count = ShelfGoals.count(List(it.finished) { "finished" } + List(it.total - it.finished) { "did_not_finish" })
        Said(ShelfGoals.line(count, it.finishBy, today), ShelfGoals.pace(count, it.finishBy, today))
    }

    @Test
    fun `finished ones stand first, then what you're reading`() = replay<List<String>, List<Int>>("shelf-goal-order") { statuses ->
        ShelfGoals.order(statuses.indices.toList()) { statuses[it] }
    }
}
