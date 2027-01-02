package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import live.bookworms.rules.GoalChoice
import live.bookworms.rules.GoalUnit
import live.bookworms.rules.HomeOrder
import live.bookworms.rules.PaceGoal

/** Your goals and Home's order, at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseGoals(private val door: SupabaseDoor) : GoalsBackend {
    private val client = door.client

    override suspend fun setYearGoal(year: Int, goal: GoalChoice?) = door.signedIn {
        door.call(
            "set_reading_goal", "p_year" to JsonPrimitive(year), "p_unit" to JsonPrimitive(goal?.unit ?: GoalUnit.Books.key),
            // Sent also when it's none: left out, the goal would stay.
            "p_target" to (goal?.let { JsonPrimitive(it.target) } ?: JsonNull),
        )
        Unit
    }

    override suspend fun closeGoalPrompt(year: Int) = row("signup_answers") { put("goal_prompt_closed_for", year) }

    override suspend fun saveDailyGoal(goal: DailyGoal) = settings {
        goal.pages?.let { put("daily_goal_pages", it) }
        goal.unit?.let { put("daily_goal_unit", it) }
        goal.minutes?.let { put("daily_goal_minutes", it) }
        goal.weekDays?.let { put("week_days_goal", it) }
    }

    override suspend fun setFinishBy(shelfId: String, day: String, remind: Boolean) = there {
        client.from("finish_goals").upsert(buildJsonObject {
            put("user_book_id", shelfId)
            put("finish_by", day)
            put("remind", remind)
        }) { onConflict = "user_book_id" }
        Unit
    }

    override suspend fun removeFinishBy(shelfId: String) = door.signedIn {
        client.from("finish_goals").delete { filter { eq("user_book_id", shelfId) } }
        Unit
    }

    override suspend fun saveShelfGoal(shelf: String?, name: String?, books: List<String>?, finishBy: String?): String = there {
        val answer = door.call("save_shelf_goal", buildJsonObject {
            shelf?.let { put("p_shelf", it) }
            name?.let { put("p_name", it) }
            books?.let { put("p_books", JsonArray(it.map(::JsonPrimitive))) }
            finishBy?.let { put("p_finish_by", it) }
        })
        door.json.parseToJsonElement(answer).jsonPrimitive.content
    }

    override suspend fun removeShelfGoal(shelf: String) = door.signedIn {
        client.from("shelf_goals").delete { filter { eq("collection_id", shelf) } }
        Unit
    }

    override suspend fun savePaceGoal(goal: PaceGoal) = door.signedIn { me ->
        client.from("pace_goals").upsert(buildJsonObject {
            put("user_id", me)
            put("unit", goal.unit.key)
            put("from_amount", goal.from)
            put("target", goal.target)
            put("ends_on", goal.endsOn)
        }) { onConflict = "user_id" }
        Unit
    }

    override suspend fun removePaceGoal() = door.signedIn { me ->
        client.from("pace_goals").delete { filter { eq("user_id", me) } }
        Unit
    }

    @Serializable
    private data class Home(@SerialName("home_order") val order: List<String> = emptyList(), @SerialName("home_hidden") val hidden: List<String> = emptyList())

    override suspend fun homeOrder(): HomeOrder = door.signedIn { me ->
        val answer = client.from("user_settings").select(Columns.raw("home_order,home_hidden")) { filter { eq("user_id", me) } }
        door.readable<Home>(door.rows(answer.data)).firstOrNull()?.let { HomeOrder.of(it.order, it.hidden) } ?: HomeOrder()
    }

    override suspend fun saveHomeOrder(order: HomeOrder) {
        val (cards, hidden) = order.stored
        settings {
            put("home_order", JsonArray(cards.map(::JsonPrimitive)))
            put("home_hidden", JsonArray(hidden.map(::JsonPrimitive)))
        }
    }

    /** Your settings are one row, which someone new may not have yet. */
    private suspend fun settings(change: JsonObjectBuilder.() -> Unit) = row("user_settings", change)

    /** Only what it [change]s in a table that has one row for each person. */
    private suspend fun row(table: String, change: JsonObjectBuilder.() -> Unit) = door.signedIn { me ->
        client.from(table).upsert(buildJsonObject {
            put("user_id", me)
            change()
        }) { onConflict = "user_id" }
        Unit
    }

    /** What it's about has to be there, and yours: the database says either way of a copy or a shelf that isn't. */
    private suspend fun <T> there(work: suspend () -> T): T = try {
        door.signedIn { work() }
    } catch (e: BackendError) {
        throw if (e.code == "23503" || e.code == "42501") BackendError(404, BackendError.GONE, "It isn't there anymore") else e
    }
}
