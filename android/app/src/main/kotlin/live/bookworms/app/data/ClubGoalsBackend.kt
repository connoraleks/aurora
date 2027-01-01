package live.bookworms.app.data

import live.bookworms.rules.ClubGoal
import live.bookworms.rules.Quest

/**
 * A club's goal for a [year], or that it has none. [contributors] of its [members] who are counted have added to it.
 * [mine] is what you added, null when you aren't counted. The [leaders] are those who added most, of who lets you know. [canEdit]: you may set it.
 */
data class GoalRow(val year: Int, val goal: ClubGoal.Goal? = null, val members: Int = 0, val contributors: Int = 0, val mine: Int? = null, val canEdit: Boolean = false, val leaders: List<Added> = emptyList()) {
    data class Added(val userId: String, val amount: Int)
}

/** What a club reads toward together. The database counts it, and decides who may see and set it. */
interface ClubGoalsBackend {
    /** For a [year], or the one the club is about now: this year, and in December next year when this one has no goal. Null when you aren't in the club. */
    suspend fun clubGoal(clubId: String, year: Int? = null): GoalRow?

    /** Without a [target] it's taken away. */
    suspend fun setClubGoal(clubId: String, year: Int, kind: ClubGoal.Kind, target: Int?)

    /** What it's on first, then what it did, the last one first. */
    suspend fun clubQuests(clubId: String): List<Quest>

    companion object {
        /** The database's no to a year or a number that a goal can't have. */
        const val NOT_THAT = "22023"
    }
}
