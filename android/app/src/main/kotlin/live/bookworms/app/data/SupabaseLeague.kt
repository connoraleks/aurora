package live.bookworms.app.data

import io.github.jan.supabase.postgrest.from
import io.github.jan.supabase.postgrest.query.Columns
import java.time.ZoneId
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.rules.Duel
import live.bookworms.rules.DuelMetric
import live.bookworms.rules.DuelStatus
import live.bookworms.rules.LeagueRow
import live.bookworms.rules.Person
import live.bookworms.rules.Reads

/** The league and duels at the database: the same questions and changes as the iPhone app's. */
internal class SupabaseLeague(private val door: SupabaseDoor) : LeagueBackend {
    private val client = door.client

    @Serializable
    private data class Joined(@SerialName("league_joined_at") val at: String? = null)

    @Serializable
    private data class Week(
        @SerialName("week_start") val start: String, @SerialName("user_id") val userId: String, val pages: Int, val finishes: Int, val days: Int, val points: Int, val rank: Int, @SerialName("days_rank") val daysRank: Int,
    )

    @Serializable
    private data class Row(
        val id: String,
        @SerialName("challenger_id") val challenger: String,
        @SerialName("opponent_id") val opponent: String,
        val metric: String,
        @SerialName("book_id") val bookId: String? = null,
        @SerialName("length_days") val days: Int? = null,
        val status: String,
        @SerialName("ends_at") val endsAt: String? = null,
        @SerialName("challenger_score") val challengerScore: Double? = null,
        @SerialName("opponent_score") val opponentScore: Double? = null,
        @SerialName("winner_id") val winner: String? = null,
    ) {
        /** Null for one of a kind this version doesn't know. */
        fun duel(): Duel? = Duel(id, challenger, opponent, DuelMetric.of(metric) ?: return null, bookId, days, DuelStatus.of(status) ?: return null, endsAt, challengerScore, opponentScore, winner)
    }

    /** By their ids, for whoever can be found. */
    private suspend fun people(ids: List<String>): Map<String, Person> =
        if (ids.isEmpty()) emptyMap() else door.readable<Person>(door.rows(client.from("profiles").select(Columns.raw(Reads.PERSON)) { filter { isIn("id", ids.distinct()) } }.data)).associateBy { it.id }

    private suspend fun books(ids: List<String>) =
        if (ids.isEmpty()) emptyMap() else door.readable<FriendBookRow>(door.rows(client.from("books").select(Columns.raw(Reads.BOOK_CARD_COLUMNS)) { filter { isIn("id", ids.distinct()) } }.data)).associate { it.id to it.card() }

    override suspend fun league(weeksAgo: Int, zone: ZoneId): LeagueBoard = door.signedIn { me ->
        coroutineScope {
            val joined = async { door.rows(client.from("user_settings").select(Columns.list("league_joined_at")) { filter { eq("user_id", me) } }.data).firstOrNull() }
            val weeks = door.readable<Week>(door.rows(door.call("friend_league", "p_tz" to JsonPrimitive(zone.id), "p_weeks_ago" to JsonPrimitive(weeksAgo))))
            val people = people(weeks.map { it.userId })
            LeagueBoard(joined.await()?.let { door.json.decodeFromJsonElement(Joined.serializer(), it).at } != null, weeks.mapNotNull { week -> people[week.userId]?.let { LeaguePlace(week.run { LeagueRow(start, userId, pages, finishes, days, points, rank, daysRank) }, it) } })
        }
    }

    override suspend fun setLeagueJoined(joined: Boolean) = door.signedIn {
        door.call("set_league_joined", "p_joined" to JsonPrimitive(joined))
        Unit
    }

    override suspend fun duels(): List<DuelWith> = door.signedIn { me ->
        coroutineScope {
            val duels = door.readable<Row>(door.rows(door.call("my_duels"))).mapNotNull { it.duel() }
            val people = async { people(duels.map { it.otherId(me) }) }
            val books = books(duels.mapNotNull { it.bookId })
            duels.mapNotNull { duel -> people.await()[duel.otherId(me)]?.let { DuelWith(duel, it, books[duel.bookId]) } }
        }
    }

    override suspend fun createDuel(opponent: String, metric: DuelMetric, days: Int?, bookId: String?, zone: ZoneId) = door.signedIn {
        door.call("create_duel", "p_opponent" to JsonPrimitive(opponent), "p_metric" to JsonPrimitive(metric.key), "p_length_days" to JsonPrimitive(days), "p_book" to JsonPrimitive(bookId), "p_tz" to JsonPrimitive(zone.id))
        Unit
    }

    override suspend fun answerDuel(id: String, accept: Boolean, zone: ZoneId) = door.signedIn {
        door.call("respond_duel", "p_duel" to JsonPrimitive(id), "p_accept" to JsonPrimitive(accept), "p_tz" to JsonPrimitive(zone.id))
        Unit
    }

    override suspend fun cancelDuel(id: String) = door.signedIn {
        door.call("cancel_duel", "p_duel" to JsonPrimitive(id))
        Unit
    }
}
