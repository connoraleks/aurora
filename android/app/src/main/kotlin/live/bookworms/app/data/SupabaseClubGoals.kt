package live.bookworms.app.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.ClubGoal
import live.bookworms.rules.Quest

/** A club's goals and quests. The database counts who keeps their reading to themselves in neither. */
internal class SupabaseClubGoals(private val door: SupabaseDoor) : ClubGoalsBackend {
    @Serializable
    private data class Goal(
        val year: Int,
        val kind: String? = null,
        val target: Int? = null,
        val progress: Int = 0,
        val members: Int = 0,
        val contributors: Int = 0,
        @SerialName("my_amount") val mine: Int? = null,
        @SerialName("can_edit") val canEdit: Boolean = false,
        val leaders: List<Leader> = emptyList(),
    )

    @Serializable
    private data class Leader(@SerialName("user_id") val userId: String, val amount: Int)

    @Serializable
    private data class QuestRow(
        val id: String, val kind: String, val month: String? = null, @SerialName("book_title") val title: String? = null, val target: Int, val progress: Int = 0, val participants: Int = 0,
        @SerialName("completed_at") val done: String? = null, @SerialName("my_pages") val mine: Int? = null,
    )

    override suspend fun clubGoal(clubId: String, year: Int?): GoalRow? = door.signedIn {
        door.readable<Goal>(door.rows(door.call("club_goal", "p_club" to JsonPrimitive(clubId), "p_year" to JsonPrimitive(year)))).firstOrNull()?.run {
            val goal = target?.let { ClubGoal.Goal(ClubGoal.Kind.of(kind) ?: throw door.unreadable("club_goal", "A goal of a kind this version doesn't know"), it, progress, this.year) }
            GoalRow(this.year, goal, members, contributors, mine, canEdit, leaders.map { GoalRow.Added(it.userId, it.amount) })
        }
    }

    override suspend fun setClubGoal(clubId: String, year: Int, kind: ClubGoal.Kind, target: Int?) = door.signedIn {
        door.call("set_club_goal", "p_club" to JsonPrimitive(clubId), "p_year" to JsonPrimitive(year), "p_kind" to JsonPrimitive(kind.key), "p_target" to JsonPrimitive(target))
        Unit
    }

    override suspend fun clubQuests(clubId: String): List<Quest> = door.signedIn {
        door.readable<QuestRow>(door.rows(door.call("club_quests", "p_club" to JsonPrimitive(clubId)))).filter { it.kind == PAGES || it.kind == HALFWAY }.map { Quest(it.id, it.kind == PAGES, it.month, it.title, it.target, it.done != null, it.progress, it.participants, it.mine) }
    }

    private companion object {
        const val PAGES = "pages"
        const val HALFWAY = "halfway"
    }
}
