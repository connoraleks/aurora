package live.bookworms.app.data

import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import io.github.jan.supabase.postgrest.query.Order
import io.github.jan.supabase.postgrest.query.filter.PostgrestFilterBuilder
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.put
import live.bookworms.rules.Person
import live.bookworms.rules.Reads

/** Clubs' polls at the database: the same questions and changes as the iPhone app's. */
internal class SupabasePolls(private val door: SupabaseDoor) : PollsBackend {
    private val client = door.client
    private val polls get() = client.from("polls")
    private val votes get() = client.from("poll_votes")

    @Serializable
    private data class Row(
        val id: String,
        val question: String,
        @SerialName("allow_multiple") val many: Boolean,
        @SerialName("closes_at") val closesAt: String? = null,
        @SerialName("closed_at") val closedAt: String? = null,
        @SerialName("created_by") val by: String? = null,
        val creator: Creator? = null,
        val options: List<Option>,
        val votes: List<Vote> = emptyList(),
    ) {
        fun poll() = Poll(
            id, question, many, options.sortedBy { it.position }.map { PollOption(it.id, it.label) }, votes.map { PollVote(it.optionId, it.userId) },
            if (by != null && creator != null) Person(by, creator.username, creator.name) else null, by, closesAt, closedAt,
        )
    }

    @Serializable
    private data class Creator(val username: String, @SerialName("display_name") val name: String)

    @Serializable
    private data class Option(val id: String, val label: String, val position: Int)

    @Serializable
    private data class Vote(@SerialName("option_id") val optionId: String, @SerialName("user_id") val userId: String)

    @Serializable
    private data class Open(@SerialName("closes_at") val closesAt: String? = null)

    override suspend fun polls(clubId: String): List<Poll> = door.signedIn {
        val answer = polls.select(Columns.raw(Reads.POLL_COLUMNS)) {
            filter { eq("club_id", clubId) }
            order("created_at", Order.DESCENDING)
            limit(MOST)
        }
        door.readable<Row>(door.rows(answer.data)).map { it.poll() }
    }

    override suspend fun openPolls(clubId: String): Int = door.signedIn {
        val answer = polls.select(Columns.list("closes_at")) {
            filter {
                eq("club_id", clubId)
                exact("closed_at", null)
            }
        }
        Instant.now().let { now -> door.readable<Open>(door.rows(answer.data)).count { isStillOpen(it.closesAt, now) } }
    }

    override suspend fun createPoll(clubId: String, question: String, options: List<String>, many: Boolean) = door.signedIn {
        door.call("create_poll", "p_club" to JsonPrimitive(clubId), "p_question" to JsonPrimitive(question), "p_options" to buildJsonArray { options.forEach { add(it) } }, "p_allow_multiple" to JsonPrimitive(many))
        Unit
    }

    private suspend fun vote(optionId: String) {
        votes.insert(buildJsonObject { put("option_id", optionId) })
    }

    /** Nothing says why a vote is still there, as in a poll that closed. So no row is a no. */
    private suspend fun takeBack(me: String, which: PostgrestFilterBuilder.() -> Unit) = door.found(votes.delete {
        filter {
            eq("user_id", me)
            which()
        }
        select(Columns.list("option_id"))
    }.data)

    override suspend fun pickOne(pollId: String, optionId: String?) = door.signedIn { me -> if (optionId != null) vote(optionId) else takeBack(me) { eq("poll_id", pollId) } }

    override suspend fun pickAny(optionId: String, on: Boolean) = door.signedIn { me ->
        if (on) try {
            vote(optionId)
        } catch (e: PostgrestRestException) {
            // It's there already.
            if (e.code != "23505") throw e
        } else takeBack(me) { eq("option_id", optionId) }
    }

    override suspend fun closePoll(id: String) = door.signedIn {
        door.found(polls.update(buildJsonObject { put("closed_at", "${Instant.now()}") }) {
            filter { eq("id", id) }
            select(Columns.list("id"))
        }.data)
    }

    override suspend fun deletePoll(id: String) = door.signedIn {
        door.found(polls.delete {
            filter { eq("id", id) }
            select(Columns.list("id"))
        }.data)
    }

    private companion object {
        // The iPhone app's.
        const val MOST = 30L
    }
}
