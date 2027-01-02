package live.bookworms.app.data

import kotlinx.serialization.Serializable
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.PaceGoal

/** What closes the day's ring and the week's. Whatever is null stays as it is. [unit] is "pages" or "minutes". */
@Serializable
data class DailyGoal(val pages: Int? = null, val unit: String? = null, val minutes: Int? = null, val weekDays: Int? = null)

/** The goals you set, which come with your stats, and the order of Home's cards. By the rules of [BookBackend]. */
interface GoalsBackend {
    /** One goal a year: a new one takes the old one's place, and null takes it away. */
    suspend fun setYearGoal(year: Int, goal: GoalChoice?)

    /** Puts Home's card that asks for this year's goal away, on all your devices. */
    suspend fun closeGoalPrompt(year: Int)

    /** All or none. */
    suspend fun saveDailyGoal(goal: DailyGoal)

    /** The [day] (YYYY-MM-DD) to finish a copy by. Only you ever see it. */
    suspend fun setFinishBy(shelfId: String, day: String, remind: Boolean)
    suspend fun removeFinishBy(shelfId: String)

    /**
     * A goal to read the books on one of your shelves, all at once. Without a [shelf] it makes one
     * called [name], and without [books] the shelf's stay as they are. Answers the shelf's id.
     */
    suspend fun saveShelfGoal(shelf: String?, name: String?, books: List<String>?, finishBy: String?): String

    /** The shelf and its books stay. */
    suspend fun removeShelfGoal(shelf: String)

    /** There's one at a time. */
    suspend fun savePaceGoal(goal: PaceGoal)
    suspend fun removePaceGoal()

    suspend fun homeOrder(): HomeOrder
    suspend fun saveHomeOrder(order: HomeOrder)
}
