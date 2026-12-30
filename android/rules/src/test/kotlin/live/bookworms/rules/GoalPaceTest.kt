package live.bookworms.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromJsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

class GoalPaceTest {
    @Serializable
    data class Said(val goal: GoalPace, val count: String, val words: String)

    /** The website works the goal out, and the phone only says how it goes. */
    @Test fun `says how the year's goal is going`() {
        for ((asked, answer) in cases("goal-pace")) {
            val website = Json.decodeFromJsonElement<Said>(answer)
            assertEquals("$asked", website, Said(website.goal, website.goal.count, website.goal.words))
        }
    }

    @Test fun `an answer without a unit counts books`() = assertEquals("3 of 24 books", GoalPace(24, 3, 12, -9, "behind", 3.5).count)
}
